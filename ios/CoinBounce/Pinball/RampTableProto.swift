import SwiftUI
import SceneKit

// MARK: - v14 弹珠台立体样台（hj 11-28：第一稿「完全没有 3D 触感」，推倒重做）
// 给 hj 判断手感用的骨架：球用 SceneKit 的真 3D 物理在倾斜的台面上滚，能冲上坡道、沿铁丝轨道绕回左边。
// 11-29 第 4 版（hj：偏暗、绕一圈碰不到机关、机关少没爽点、挡板不灵）：发球后先掉进蘑菇柱区；加三连靶、吸球洞、
// 多球大奖、得分飘字；挡板改成 UIKit 原生触摸；整体调亮。不花币。入口：-startPinball -pinballProto（加 -pinballDemo 自动打）。
final class RampTableScene: NSObject, SCNSceneRendererDelegate, SCNPhysicsContactDelegate {
    let scene = SCNScene()
    let cameraNode = SCNNode()
    private let table = SCNNode()          // 整张台面（最后整体后仰 tilt 度）
    private var balls: [SCNNode] = []      // 第一个是主球；多球大奖时后面多两个
    private var bumperCaps: [SCNNode] = [], bumperLights: [SCNNode] = []
    private var pyramidTop = SCNNode()
    private var drops: [SCNNode] = []
    private var dropDown: Set<Int> = []
    private var holeGlow = SCNNode()
    private let deflector = SCNNode()
    /// 摆片的中间角度（从上端指向右下，约 61 度）和左右各摆多少、摆一个来回多少秒
    static let deflectorBase: Float = -1.063, deflectorSwing: Float = 0.5, deflectorPeriod: Double = 2.3
    static func deflectorAngle(at clock: Double) -> Float { deflectorBase + deflectorSwing * Float(sin(clock * 2 * .pi / deflectorPeriod)) }
    private let camPos = SCNVector3(0, 21.4, 15.6), camLook = SCNVector3(0, 0.5, 1.0)
    private let args = ProcessInfo.processInfo.arguments
    private lazy var demo = args.contains("-pinballDemo")
    private lazy var logging = args.contains("-protoLog")
    private var lastLaunch: TimeInterval = 0
    /// 台子自己的钟（秒）：只在画面跑的时候走，快进（-protoFast，校准返还率用）时走得快。保球、连击、机关的计时都用它
    private(set) var clock: Double = 0
    private lazy var speed: Float = args.contains("-protoFast") ? 3 : 1
    /// 自动演示的水平（-botSkill 0…1，默认 1 = 每球都打、没有延迟）：每次机会有 1-skill 的可能不出手，出手前随机慢 0–0.12 秒
    private lazy var botSkill: Float = {
        if let i = args.firstIndex(of: "-botSkill"), i + 1 < args.count, let v = Float(args[i + 1]) { return max(0, min(1, v)) }
        return 1
    }()
    private var launchAsked: TimeInterval = 0
    private var slowSince: [ObjectIdentifier: TimeInterval] = [:]
    private var onRail: Set<ObjectIdentifier> = []
    private var lastTime: TimeInterval = 0
    private var lastLog: TimeInterval = 0
    private var held: (ball: SCNNode, until: TimeInterval)?
    private var holeReady: TimeInterval = 0
    private var pendingMultiball = false
    private var resetDropsAt: TimeInterval = 0
    // 1.3 下半场机关
    private let turntable = SCNNode()
    private var onDisc: Set<ObjectIdentifier> = []
    private var fountainSprays: [SCNParticleSystem] = []
    private var fountainPads: [SCNNode] = []
    private var fountainReady: [Double] = [0, 0]
    private var fountainHit: Set<Int> = []
    private var mouthFace = SCNNode()
    private var mouthClosed: UIImage?, mouthOpen: UIImage?
    private var mouthJaw: SCNNode?
    private let centerpiece = SCNNode()
    private var nextPopAt: Double = 4
    private var eruption: SCNParticleSystem?
    private let post = SCNNode()
    private var postBody: SCNPhysicsBody?
    private var postUntil: Double = 0
    private var postDropAt: Double = 0
    private var scoopHeld: (ball: SCNNode, until: Double)?
    private var scoopReady: Double = 0
    private var scoopGlow = SCNNode()

    /// 台面上发生的事（主线程回调）：计分、飘字、金币都在 RampTableGame 里
    var onEvent: ((RampTableRules.Event) -> Void)?
    /// 自动演示时球在发射道里等着、但这一球还没付币：请外面开一球
    var onWantsTurn: (() -> Void)?
    /// 这一球打完了（最后一颗球掉下去，而且不在保球时间里）
    var onTurnEnd: (() -> Void)?
    /// 这一球付过币了（主线程设）。没付不发球
    var turnPaid = false
    private var savedThisTurn = false, freeRelaunch = false
    private var lastWant: TimeInterval = 0
    private func emit(_ e: RampTableRules.Event) { DispatchQueue.main.async { self.onEvent?(e) } }
    private func sound(_ s: SoundEffect) { DispatchQueue.main.async { AudioManager.shared.play(s) } }

    /// 一块挡板：角度自己一帧一帧推（不用动作），这样知道它这一帧扫过了哪里、转得多快，
    /// 球被扫到时按「板面速度」算出球该飞多快——只靠物理引擎的话，板一帧转十几度，球经常被穿过去或者只是被挤开
    private final class Flipper {
        let node = SCNNode()
        let left: Bool
        let pivot: SCNVector3
        var angle: Float
        var pressed = false
        var pressedAt: TimeInterval = 0
        var wantUp = false
        var kicked: Set<ObjectIdentifier> = []
        var botRelease: TimeInterval = 0, botCooldown: TimeInterval = 0, botPressAt: TimeInterval = 0
        var rest: Float { left ? -0.44 : 0.44 }
        var up: Float { left ? 0.52 : -0.52 }
        init(left: Bool, pivot: SCNVector3) { self.left = left; self.pivot = pivot; angle = left ? -0.44 : 0.44 }
        /// 板的方向（从轴指向板尖）和朝台面远端的法线，台面坐标的 (x, z)
        var dir: (Float, Float) { left ? (cos(angle), -sin(angle)) : (-cos(angle), sin(angle)) }
        var normal: (Float, Float) { (-sin(angle), -cos(angle)) }
        /// 球相对板：沿板的距离 a、离板面中线的高度 h
        func local(_ p: SCNVector3) -> (a: Float, h: Float) {
            let rx = p.x - pivot.x, rz = p.z - pivot.z
            return (rx * dir.0 + rz * dir.1, rx * normal.0 + rz * normal.1)
        }
    }
    private let flipperL = Flipper(left: true, pivot: SCNVector3(-2.7, 0.27, 7.3))
    private let flipperR = Flipper(left: false, pivot: SCNVector3(1.9, 0.27, 7.3))
    static let flipperLength: Float = 1.75
    /// 板抬起 / 落下的角速度（弧度/秒）；击球力度按 kickRate 算（板转得更快只是为了跟手，不让球飞得更猛）
    static let flipUpRate: Float = 26, flipDownRate: Float = 12, kickRate: Float = 15
    /// 点一下就松手，板也至少抬这么久（不然轻点一下板刚动就落回去，打不到球）
    static let minUpTime: TimeInterval = 0.1

    static let tilt: Float = 9 * .pi / 180
    static let ballR: CGFloat = 0.28
    static let hole = SCNVector3(3.45, 0, -3.2)
    /// 1.3 下半场：转盘（球滚上去被带着转、甩向一边）、右下吞球口、两挡板中间的救球柱
    static let disc = SCNVector3(-3.7, 0, 2.75), discR: Float = 1.05
    /// 转盘带球的切向加速度（台面单位/秒²）和转盘转速（弧度/秒，逆时针看）
    static let discPush: Float = 16, discSpin: Float = 2.4
    static let scoop = SCNVector3(3.15, 0, 2.6)
    /// 粒子用的柔边圆点（不给图的话粒子是方块）
    static let softDot: UIImage = {
        UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32)).image { ctx in
            let colors = [UIColor.white.cgColor, UIColor.white.withAlphaComponent(0).cgColor] as CFArray
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
            ctx.cgContext.drawRadialGradient(g, startCenter: CGPoint(x: 16, y: 16), startRadius: 0, endCenter: CGPoint(x: 16, y: 16), endRadius: 16, options: [])
        }
    }()
    /// 两个喷泉（球最常走的左墙和右侧通道上，12-15 记录约 1 万个球位置得出）：位置、把球冲向哪边
    static let fountains: [(pos: SCNVector3, push: (Float, Float))] = [(SCNVector3(-4.45, 0, 0.3), (5.5, -5)), (SCNVector3(3.3, 0, -0.6), (-6, -3.5))]
    static let fountainR: Float = 0.45
    /// 中央机关多久随机突起一次（秒）、突起时离它多近的球会被弹开、弹多猛
    static let popEvery: ClosedRange<Double> = 3...7
    static let popReach: Float = 1.7, popKick: Float = 9
    /// 机关当场送 1 枚金币的机会（12-15 校准：全送时每球共返 1.4 枚，太多；0.25/0.05/0.05 时两台约 0.71–0.80 枚，取这组约 0.8–0.9 枚，和改版前 0.83–0.89 一致）
    static let mouthCoinChance: Float = 0.35, fountainCoinChance: Float = 0.06, popCoinChance: Float = 0.06
    /// 嘴吐球的随机速度范围（朝台面上方，hj：不要直接掉到两挡板中间）
    static func mouthEject() -> SCNVector3 { SCNVector3(Float.random(in: -8 ... -2), 0, Float.random(in: -16 ... -11)) }
    static let postPos = SCNVector3(-0.42, 0, 8.45)
    /// 救球柱亮着多久（秒，台子的钟）
    static let postLitTime: Double = 25
    /// 转盘给球的切向推力方向（逆时针）：球在 (dx, dz) 处，推向 (-dz, dx)
    static func discTangent(dx: Float, dz: Float) -> (Float, Float) {
        let l = max(0.001, hypot(dx, dz)); return (-dz / l, dx / l)
    }
    private static let catBall = 1, catTable = 2, catBumper = 4, catTarget = 8

    let theme: PinballTheme
    init(theme: PinballTheme = .pharaoh) {
        self.theme = theme
        super.init()
        build()
    }

    // MARK: 材质
    private func pbr(_ c: UIColor, metal: CGFloat, rough: CGFloat, glow: UIColor? = nil, intensity: CGFloat = 1) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = c
        m.metalness.contents = metal
        m.roughness.contents = rough
        if let glow { m.emission.contents = glow; m.emission.intensity = intensity }
        return m
    }
    private lazy var chrome = pbr(UIColor(white: 0.92, alpha: 1), metal: 1, rough: 0.12)
    private lazy var gold = pbr(UIColor(red: 1, green: 0.76, blue: 0.25, alpha: 1), metal: 1, rough: 0.22)
    private lazy var wood = pbr(UIColor(red: 0.42, green: 0.1, blue: 0.08, alpha: 1), metal: 0.1, rough: 0.5)
    private lazy var rubber = pbr(UIColor(red: 0.85, green: 0.08, blue: 0.14, alpha: 1), metal: 0, rough: 0.4)
    private lazy var invisible: SCNMaterial = {
        let m = SCNMaterial(); m.colorBufferWriteMask = []; m.writesToDepthBuffer = false; return m
    }()

    // MARK: 搭建
    private func staticBody(_ g: SCNGeometry, restitution: CGFloat, friction: CGFloat, category: Int = catTable) -> SCNPhysicsBody {
        let b = SCNPhysicsBody(type: .static, shape: SCNPhysicsShape(geometry: g, options: nil))
        b.restitution = restitution
        b.friction = friction
        b.categoryBitMask = category
        b.contactTestBitMask = category == Self.catTable ? 0 : Self.catBall
        return b
    }

    @discardableResult
    private func solid(_ g: SCNGeometry, _ m: SCNMaterial, at p: SCNVector3, restitution: CGFloat = 0.35, friction: CGFloat = 0.25, category: Int = catTable,
                       in parent: SCNNode? = nil) -> SCNNode {
        g.firstMaterial = m
        let n = SCNNode(geometry: g)
        n.position = p
        n.physicsBody = staticBody(g, restitution: restitution, friction: friction, category: category)
        (parent ?? table).addChildNode(n)
        return n
    }

    @discardableResult
    private func prop(_ g: SCNGeometry, _ m: SCNMaterial, at p: SCNVector3, in parent: SCNNode? = nil) -> SCNNode {
        g.firstMaterial = m
        let n = SCNNode(geometry: g)
        n.position = p
        (parent ?? table).addChildNode(n)
        return n
    }

    /// 从 a 到 b 的一堵墙（台面坐标，y 是墙底的高度）
    @discardableResult
    private func wall(_ ax: Float, _ az: Float, _ bx: Float, _ bz: Float, y: Float = 0, height: Float = 0.9, thick: Float = 0.22,
                      _ m: SCNMaterial? = nil, restitution: CGFloat = 0.4) -> SCNNode {
        let len = hypot(bx - ax, bz - az)
        let n = solid(SCNBox(width: CGFloat(len + thick), height: CGFloat(height), length: CGFloat(thick), chamferRadius: 0.04), m ?? chrome,
                      at: SCNVector3((ax + bx) / 2, y + height / 2, (az + bz) / 2), restitution: restitution)
        n.eulerAngles.y = -atan2(bz - az, bx - ax)
        return n
    }

    /// 背景：上深紫、下暗红的赌场厅色（原来是纯黑，hj 说偏暗）
    private static func roomBackdrop() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 64, height: 512)).image { ctx in
            let colors = [UIColor(red: 0.2, green: 0.07, blue: 0.3, alpha: 1).cgColor, UIColor(red: 0.42, green: 0.08, blue: 0.14, alpha: 1).cgColor,
                          UIColor(red: 0.16, green: 0.03, blue: 0.06, alpha: 1).cgColor] as CFArray
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.55, 1])!
            ctx.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: 512), options: [])
        }
    }

    private func build() {
        // 物理：重力加大、台面斜 9 度（球沿台面的加速度约 11，接近真机的手感），步长细一点防止球穿墙
        scene.physicsWorld.gravity = SCNVector3(0, -70, 0)
        scene.physicsWorld.timeStep = 1.0 / 240
        scene.physicsWorld.contactDelegate = self
        scene.physicsWorld.speed = CGFloat(speed)
        scene.background.contents = Self.roomBackdrop()

        // 台面：10 宽、20 长，远端在 -z。碰撞用一块看不见的厚板，画贴在一张平面上
        solid(SCNBox(width: 10, height: 0.4, length: 20, chamferRadius: 0), invisible, at: SCNVector3(0, -0.2, 0), friction: 0.12)
        let floorM = pbr(.white, metal: 0, rough: 0.5)
        floorM.diffuse.contents = UIImage(named: theme.fieldImage) ?? theme.fieldColor
        floorM.emission.contents = UIImage(named: theme.fieldImage) ?? theme.fieldColor     // 自己带一点亮度，暗处的图案也看得清
        floorM.emission.intensity = 0.22 * theme.fieldBrightness
        floorM.multiply.contents = UIColor(white: theme.fieldBrightness, alpha: 1)   // hj 12-15：萌宠台太亮，白球看不清
        floorM.clearCoat.contents = 0.06
        let art = prop(SCNPlane(width: 10, height: 20), floorM, at: SCNVector3Zero)
        art.eulerAngles.x = -.pi / 2
        // 玻璃盖（看不见）：球飞不出去
        solid(SCNBox(width: 10, height: 0.2, length: 20, chamferRadius: 0), invisible, at: SCNVector3(0, 2.9, 0))
        // 机柜：两侧和远端高，靠玩家这边矮（不挡挡板）；再往外一块台沿
        for (x, z, w, l) in [(Float(-5.3), Float(0), Float(0.6), Float(21.2)), (5.3, 0, 0.6, 21.2), (0, -10.3, 11.2, 0.6)] {
            solid(SCNBox(width: CGFloat(w), height: 1.8, length: CGFloat(l), chamferRadius: 0.1), wood, at: SCNVector3(x, 0.5, z))
        }
        solid(SCNBox(width: 11.2, height: 1.2, length: 0.6, chamferRadius: 0.1), wood, at: SCNVector3(0, 0.2, 10.3))
        // 四边再各加一堵看不见的高墙，一直顶到玻璃：球被弹飞起来也翻不出机柜
        for (x, z, w, l) in [(Float(-5.3), Float(0), Float(0.6), Float(21.2)), (5.3, 0, 0.6, 21.2), (0, -10.3, 11.2, 0.6), (0, 10.3, 11.2, 0.6)] {
            solid(SCNBox(width: CGFloat(w), height: 3.2, length: CGFloat(l), chamferRadius: 0), invisible, at: SCNVector3(x, 1.4, z))
        }
        prop(SCNBox(width: 11.2, height: 1.2, length: 4, chamferRadius: 0.1), wood, at: SCNVector3(0, 0.19, 12.6))
        // 金色包边：两侧机柜顶上各一条、近端一条
        for x: Float in [-5.3, 5.3] { prop(SCNBox(width: 0.2, height: 0.1, length: 21.2, chamferRadius: 0.04), gold, at: SCNVector3(x, 1.43, 0)) }
        prop(SCNBox(width: 11.2, height: 0.08, length: 0.14, chamferRadius: 0.03), gold, at: SCNVector3(0, 0.82, 10.05))
        // 背板：立在远端的灯箱画（真机的 backglass）
        let glassM = SCNMaterial()
        glassM.lightingModel = .constant
        glassM.diffuse.contents = UIImage(named: theme.backdropImage)
        let back = prop(SCNPlane(width: 11.2, height: 4.38), glassM, at: SCNVector3(0, 1.4 + 2.19, -10.5))
        back.eulerAngles.x = -0.12
        prop(SCNBox(width: 11.4, height: 0.16, length: 0.2, chamferRadius: 0.05), gold, at: SCNVector3(0, 1.42, -10.2))

        // 拱顶：半圆
        let n = 14
        for i in 0..<n {
            let a0 = Float.pi * Float(i) / Float(n), a1 = Float.pi * Float(i + 1) / Float(n)
            wall(5 * cos(a0), -5 - 5 * sin(a0), 5 * cos(a1), -5 - 5 * sin(a1), height: 1.0)
            wall(5.1 * cos(a0), -5 - 5.1 * sin(a0), 5.1 * cos(a1), -5 - 5.1 * sin(a1), y: 1.0, height: 1.8, invisible)   // 上面接一段看不见的，球翻不过拱顶
        }
        // 拱顶正中偏左一块挡片：发出来的球沿拱顶滑到这里被拨下来，掉进蘑菇柱区（原来会一路滑到左墙，什么都碰不到）
        // hj 11-29：固定的挡片每次都把球送到同一个蘑菇柱上 → 改成绕上端来回摆的摆片，球碰到它时它在哪个角度，落点就偏到哪边
        let dl: Float = 1.55
        let dg = SCNBox(width: CGFloat(dl), height: 0.9, length: 0.18, chamferRadius: 0.05)
        deflector.position = SCNVector3(-1.5, 0.45, -9.7)
        deflector.eulerAngles.y = Self.deflectorBase
        prop(dg, gold, at: SCNVector3(dl / 2, 0, 0), in: deflector)
        prop(SCNCylinder(radius: 0.16, height: 1.0), chrome, at: SCNVector3Zero, in: deflector)
        let dBody = SCNPhysicsBody(type: .kinematic, shape: SCNPhysicsShape(shapes: [SCNPhysicsShape(geometry: dg, options: nil)],
                                                                             transforms: [NSValue(scnMatrix4: SCNMatrix4MakeTranslation(dl / 2, 0, 0))]))
        dBody.restitution = 0.55
        dBody.friction = 0.2
        dBody.categoryBitMask = Self.catTable
        deflector.physicsBody = dBody
        table.addChildNode(deflector)
        // 发射轨道的内墙；两侧通往挡板的斜导轨
        wall(4.2, -4.6, 4.2, 10)
        let slingL = wall(-5, 3.2, -2.9, 7.05, restitution: 0.25), slingR = wall(4.2, 3.2, 2.1, 7.05, restitution: 0.25)
        // 两条导轨带弹射：球撞得够重就被弹回场内（轻轻滚下来的不弹）
        for (n, name) in [(slingL, "slingL"), (slingR, "slingR")] {
            n.name = name
            n.physicsBody?.categoryBitMask = Self.catBumper
            n.physicsBody?.contactTestBitMask = Self.catBall
            n.geometry?.firstMaterial = rubber
        }
        // 弹射导轨上端各一根镀铬立柱，顶上红帽
        for x: Float in [-4.86, 4.06] {
            prop(SCNCylinder(radius: 0.17, height: 1.05), chrome, at: SCNVector3(x, 0.52, 3.15))
            prop(SCNSphere(radius: 0.2), rubber, at: SCNVector3(x, 1.08, 3.15))
        }
        // 发射轨道底下的挡块
        solid(SCNBox(width: 0.8, height: 0.8, length: 0.4, chamferRadius: 0.05), rubber, at: SCNVector3(4.6, 0.4, 9.4), restitution: 0.1)

        buildFlippers()
        buildBumpers()
        buildRamp()
        buildPyramid()
        buildDropTargets()
        buildHole()
        buildLowerField()
        balls = [makeBall()]
        resetBall(balls[0])
        buildLightsAndCamera()

        table.eulerAngles.x = Self.tilt
        scene.rootNode.addChildNode(table)
    }

    private func buildFlippers() {
        for f in [flipperL, flipperR] {
            let dir: Float = f.left ? 1 : -1
            let L = CGFloat(Self.flipperLength)
            f.node.position = f.pivot
            f.node.eulerAngles.y = f.angle
            let g = SCNBox(width: L, height: 0.5, length: 0.34, chamferRadius: 0.16)
            prop(g, pbr(UIColor(red: 0.92, green: 0.1, blue: 0.18, alpha: 1), metal: 0.1, rough: 0.25, glow: UIColor(red: 0.5, green: 0, blue: 0.08, alpha: 1), intensity: 0.5),
                 at: SCNVector3(dir * Float(L) / 2, 0, 0), in: f.node)
            // 碰撞体挂在轴上（形状往板的方向偏半个板长），跟着轴转
            let shape = SCNPhysicsShape(shapes: [SCNPhysicsShape(geometry: g, options: nil)],
                                        transforms: [NSValue(scnMatrix4: SCNMatrix4MakeTranslation(dir * Float(L) / 2, 0, 0))])
            let body = SCNPhysicsBody(type: .kinematic, shape: shape)
            body.restitution = 0.3
            body.friction = 0.4
            body.categoryBitMask = Self.catTable
            f.node.physicsBody = body
            prop(SCNCylinder(radius: 0.2, height: 0.56), chrome, at: SCNVector3Zero, in: f.node)
            table.addChildNode(f.node)
        }
    }

    /// 手指按下 / 抬起（主线程调）
    func setFlipper(left: Bool, up: Bool) {
        let f = left ? flipperL : flipperR
        guard f.pressed != up else { return }
        f.pressed = up
        if up {
            f.pressedAt = CACurrentMediaTime()
            HapticManager.shared.slotColumnStop()
        }
    }

    /// 每帧推挡板的角度；板往上扫的时候碰到球，就按板面在那一点的速度把球打出去
    private func stepFlipper(_ f: Flipper, dt: Float, time: TimeInterval) {
        f.wantUp = f.pressed || time - f.pressedAt < Self.minUpTime
        let target = f.wantUp ? f.up : f.rest
        if !f.wantUp { f.kicked.removeAll() }
        guard f.angle != target else { return }
        let rate = f.wantUp ? Self.flipUpRate : Self.flipDownRate
        let d = target - f.angle
        f.angle += abs(d) <= rate * dt ? d : (d > 0 ? 1 : -1) * rate * dt
        f.node.eulerAngles.y = f.angle
        guard f.wantUp else { return }
        for ball in balls {
            let id = ObjectIdentifier(ball), p = ball.presentation.position
            guard !f.kicked.contains(id), p.y < 0.9, let body = ball.physicsBody else { continue }
            let (a, h) = f.local(p)
            guard a > -0.05, a < Self.flipperLength + 0.25, h > -0.5, h < 0.55 else { continue }
            let n = f.normal
            let v = table.convertVector(body.velocity, from: nil)
            let vn = v.x * n.0 + v.z * n.1
            let vs = Self.kickRate * max(a, 0.3)
            let out = vs + 0.35 * (vs - vn)
            guard out > vn else { continue }
            let dv = table.convertVector(SCNVector3((out - vn) * n.0, 0, (out - vn) * n.1), to: nil)
            body.velocity = SCNVector3(body.velocity.x + dv.x, body.velocity.y + dv.y, body.velocity.z + dv.z)
            f.kicked.insert(id)
            if logging { print(String(format: "PB KICK %@ a=%.2f h=%.2f vn=%.1f out=%.1f", f.left ? "L" : "R", a, h, vn, out)) }
        }
    }

    private func buildBumpers() {
        let colors = [UIColor(red: 1, green: 0.42, blue: 0.16, alpha: 1), UIColor(red: 0.1, green: 0.85, blue: 0.78, alpha: 1),
                      UIColor(red: 1, green: 0.78, blue: 0.25, alpha: 1), UIColor(red: 0.95, green: 0.25, blue: 0.75, alpha: 1)]
        // 四个蘑菇柱围成一窝，正好在挡片下面：发出来的球先掉进这里弹几下
        // 1.3：下半场再加两个小蘑菇柱（挡板上方两侧，让下面也热闹；位置避开挡板打坡道、金字塔、吞球口的线路）
        for (k, p) in [(Float(0.5), Float(-6.7), Float(1)), (2.6, -6.2, 1), (1.6, -4.4, 1), (-0.1, -4.8, 1), (-2.1, 5.0, 0.62), (2.4, 5.0, 0.62)].enumerated() {
            let s = p.2
            // 白瓷柱身 + 两道金箍 + 彩色圆顶帽（帽檐一圈金边、顶上一颗金钮）
            let enamel = pbr(UIColor(white: 0.93, alpha: 1), metal: 0.05, rough: 0.25)
            enamel.clearCoat.contents = 0.8
            let body = solid(SCNCylinder(radius: CGFloat(0.5 * s), height: 0.9), enamel, at: SCNVector3(p.0, 0.45, p.1), restitution: 0.9, category: Self.catBumper)
            body.name = "bumper\(k)"
            prop(SCNTorus(ringRadius: CGFloat(0.51 * s), pipeRadius: 0.05), gold, at: SCNVector3(p.0, 0.12, p.1))
            prop(SCNTorus(ringRadius: CGFloat(0.51 * s), pipeRadius: 0.04), gold, at: SCNVector3(p.0, 0.6, p.1))
            let m = pbr(colors[k % colors.count], metal: 0.2, rough: 0.2, glow: colors[k % colors.count], intensity: 0.22)
            m.clearCoat.contents = 1.0
            let cap = SCNNode()
            cap.position = SCNVector3(p.0, 0.95, p.1)
            table.addChildNode(cap)
            cap.scale = SCNVector3(s, 1, s)
            let dome = SCNSphere(radius: 0.7)
            dome.segmentCount = 36
            prop(dome, m, at: SCNVector3Zero, in: cap).scale = SCNVector3(1, 0.36, 1)
            prop(SCNTorus(ringRadius: 0.69, pipeRadius: 0.045), gold, at: SCNVector3Zero, in: cap)
            prop(SCNSphere(radius: 0.13), gold, at: SCNVector3(0, 0.24, 0), in: cap)
            bumperCaps.append(cap)
            let l = SCNNode()
            l.light = SCNLight()
            l.light!.type = .omni
            l.light!.color = colors[k % colors.count]
            l.light!.intensity = 45
            l.light!.attenuationEndDistance = 3.5
            l.position = SCNVector3(p.0, 1.8, p.1)
            table.addChildNode(l)
            bumperLights.append(l)
        }
    }

    /// 坡道（从台面中左冲上二层）+ 铁丝轨道（在远端拐个 U 形弯，沿左墙把球送回左挡板上方）
    private func buildRamp() {
        // 坡道：z 1.5 → -4.5，升到 1.25 高。两边的护板一直落到台面，球钻不到坡道底下
        let rise: Float = 1.3, run: Float = 6
        let len = hypot(rise, run), ang = atan2(rise, run)
        let rampM = pbr(UIColor(red: 0.1, green: 0.5, blue: 0.55, alpha: 1), metal: 0.3, rough: 0.3, glow: UIColor(red: 0.1, green: 0.85, blue: 0.78, alpha: 1), intensity: 0.25)
        let sideM = pbr(UIColor(red: 0.07, green: 0.14, blue: 0.5, alpha: 1), metal: 0.5, rough: 0.3)      // 青金石蓝，配台面
        let ramp = SCNNode()
        ramp.position = SCNVector3(-1.6, rise / 2 - 0.05, -1.5)
        ramp.eulerAngles.x = ang
        table.addChildNode(ramp)
        solid(SCNBox(width: 1.3, height: 0.1, length: CGFloat(len), chamferRadius: 0), rampM, at: SCNVector3Zero, restitution: 0.1, friction: 0.1, in: ramp)
        // 坡道面：把台面图上坡道那一条（青金石底、金箭头）贴上来，自己带亮度
        let faceM = pbr(.white, metal: 0.1, rough: 0.35)
        faceM.diffuse.contents = UIImage(named: theme.rampImage)
        faceM.emission.contents = UIImage(named: theme.rampImage)
        faceM.emission.intensity = 0.35
        let face = prop(SCNPlane(width: 1.3, height: CGFloat(len)), faceM, at: SCNVector3(0, 0.052, 0), in: ramp)
        face.eulerAngles.x = -.pi / 2
        for dx: Float in [-0.7, 0.7] {
            solid(SCNBox(width: 0.1, height: 2.2, length: CGFloat(len), chamferRadius: 0.02), sideM, at: SCNVector3(dx, -0.55, 0), restitution: 0.3, in: ramp)
            let rail = prop(SCNCylinder(radius: 0.07, height: CGFloat(len)), gold, at: SCNVector3(dx, 0.56, 0), in: ramp)
            rail.eulerAngles.x = .pi / 2
        }
        // 坡道背面封成一个尖角（平的话球会停在上面）
        wall(-1.6, -5.25, -2.38, -4.4, height: 1.15, thick: 0.12, sideM, restitution: 0.3)
        wall(-1.6, -5.25, -0.82, -4.4, height: 1.15, thick: 0.12, sideM, restitution: 0.3)

        // 铁丝轨道经过的点：先在远端转 180 度（10 小段），再沿左墙一路往下，在 z=2 的地方把球放回台面
        var pts: [SCNVector3] = [SCNVector3(-1.6, 1.31, -4.5)]
        let cx: Float = -2.95, cz: Float = -4.5, r: Float = 1.35
        for i in 1...10 {
            let a = Float.pi * Float(i) / 10
            pts.append(SCNVector3(cx + r * cos(a), 1.31 - 0.017 * Float(i), cz - r * sin(a)))
        }
        pts += [SCNVector3(-4.3, 1.0, -2.5), SCNVector3(-4.3, 0.9, -0.5), SCNVector3(-4.3, 0.8, 1.0), SCNVector3(-4.3, 0.75, 2.0)]
        for i in 0..<(pts.count - 1) {
            let a = pts[i], b = pts[i + 1]
            let d = SCNVector3(b.x - a.x, b.y - a.y, b.z - a.z)
            let l = (d.x * d.x + d.y * d.y + d.z * d.z).squareRoot()
            let seg = SCNNode()
            seg.position = SCNVector3((a.x + b.x) / 2, (a.y + b.y) / 2, (a.z + b.z) / 2)
            seg.look(at: b, up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1))   // 这时 table 还没后仰：台面坐标 = 世界坐标
            table.addChildNode(seg)
            solid(SCNBox(width: 1.0, height: 0.06, length: CGFloat(l + 0.12), chamferRadius: 0), invisible, at: SCNVector3(0, -0.03, 0), restitution: 0.05, friction: 0.05, in: seg)
            for dx: Float in [-0.46, 0.46] {
                solid(SCNBox(width: 0.08, height: 1.3, length: CGFloat(l + 0.1), chamferRadius: 0), invisible, at: SCNVector3(dx, 0.62, 0), restitution: 0.05, friction: 0.03, in: seg)
                // 看得见的是四根镀铬的管：下面两根托着球，上面两根拦着球
                for (ox, oy) in [(dx * 0.5, Float(-0.03)), (dx, Float(0.36))] {
                    let tube = prop(SCNCylinder(radius: 0.065, height: CGFloat(l + 0.08)), chrome, at: SCNVector3(ox, oy, 0), in: seg)
                    tube.eulerAngles.x = .pi / 2
                }
            }
        }
        // 轨道的支柱（只是样子，不挡球）
        for p in [pts[3], pts[8], pts[11], pts[12], pts[13]] {
            prop(SCNCylinder(radius: 0.05, height: CGFloat(p.y)), gold, at: SCNVector3(p.x - 0.5, p.y / 2, p.z))
        }
    }

    /// 中央机关：法老台是金字塔，恐龙台是火山。球打到前面的靶子，塔尖（火山口）升起来亮一下；
    /// 1.3（hj 12-15）：每隔 3–7 秒随机猛地突起一次，附近的球被弹向随机方向；平时碰到也会被往随机方向拨一下
    private func buildPyramid() {
        centerpiece.position = SCNVector3(1.9, 0, -0.6)
        table.addChildNode(centerpiece)
        if theme == .pharaoh {
            prop(SCNPyramid(width: 1.75, height: 1.2, length: 1.75), pbr(UIColor(red: 0.95, green: 0.68, blue: 0.22, alpha: 1), metal: 0.9, rough: 0.38), at: SCNVector3Zero, in: centerpiece).eulerAngles.y = .pi / 4
            pyramidTop = prop(SCNPyramid(width: 0.9, height: 0.75, length: 0.9),
                              pbr(UIColor(red: 1, green: 0.8, blue: 0.3, alpha: 1), metal: 1, rough: 0.15, glow: UIColor(red: 1, green: 0.75, blue: 0.2, alpha: 1), intensity: 0.6),
                              at: SCNVector3(1.9, 0.78, -0.6))
            pyramidTop.eulerAngles.y = .pi / 4
        } else if theme == .dinosaur {
            // 火山：深褐色的锥、顶上一圈发光的岩浆口
            let cone = SCNCone(topRadius: 0.28, bottomRadius: 1.0, height: 1.25)
            cone.radialSegmentCount = 28
            prop(cone, pbr(UIColor(red: 0.62, green: 0.36, blue: 0.2, alpha: 1), metal: 0.1, rough: 0.6, glow: UIColor(red: 0.5, green: 0.12, blue: 0.02, alpha: 1), intensity: 0.35), at: SCNVector3(0, 0.62, 0), in: centerpiece)
            for (h, r) in [(Float(0.25), Float(0.92)), (0.55, 0.72)] {      // 两道深色岩层
                prop(SCNTorus(ringRadius: CGFloat(r), pipeRadius: 0.05), pbr(UIColor(red: 1, green: 0.42, blue: 0.05, alpha: 1), metal: 0, rough: 0.4, glow: UIColor(red: 1, green: 0.35, blue: 0.02, alpha: 1), intensity: 1.4), at: SCNVector3(0, h, 0), in: centerpiece)
            }
            pyramidTop = prop(SCNCylinder(radius: 0.27, height: 0.12),
                              pbr(UIColor(red: 1, green: 0.4, blue: 0.05, alpha: 1), metal: 0, rough: 0.4, glow: UIColor(red: 1, green: 0.45, blue: 0.05, alpha: 1), intensity: 2.2),
                              at: SCNVector3(1.9, 1.24, -0.6))
            let fire = SCNParticleSystem()
            fire.birthRate = 0
            fire.particleLifeSpan = 0.9
            fire.particleSize = 0.18
            fire.particleColor = UIColor(red: 1, green: 0.5, blue: 0.1, alpha: 1)
            fire.particleColorVariation = SCNVector4(0.05, 0.2, 0.1, 0)
            fire.emitterShape = SCNSphere(radius: 0.2)
            fire.particleVelocity = 4; fire.particleVelocityVariation = 2
            fire.emittingDirection = SCNVector3(0, 1, 0); fire.spreadingAngle = 35
            fire.acceleration = SCNVector3(0, -6, 0)
            fire.blendMode = .additive
            fire.particleImage = Self.softDot
            fire.isAffectedByGravity = false
            let fn = SCNNode(); fn.position = SCNVector3(1.9, 1.3, -0.6)
            fn.addParticleSystem(fire)
            table.addChildNode(fn)
            eruption = fire
        } else if theme == .space {
            // 发射台 + 火箭：突起时火箭往上一窜，底下喷出蓝白色的尾焰
            let padM = pbr(UIColor(red: 0.55, green: 0.58, blue: 0.68, alpha: 1), metal: 0.85, rough: 0.3)
            let pad = SCNCylinder(radius: 0.95, height: 0.3); pad.radialSegmentCount = 32
            prop(pad, padM, at: SCNVector3(0, 0.15, 0), in: centerpiece)
            let ringM = pbr(UIColor(red: 0.2, green: 1, blue: 0.9, alpha: 1), metal: 0, rough: 0.3, glow: UIColor(red: 0.2, green: 1, blue: 0.9, alpha: 1), intensity: 1.5)
            prop(SCNTorus(ringRadius: 0.95, pipeRadius: 0.05), ringM, at: SCNVector3(0, 0.3, 0), in: centerpiece)
            let rocket = SCNNode()
            rocket.position = SCNVector3(1.9, 0.3, -0.6)
            table.addChildNode(rocket)
            let white = pbr(UIColor(white: 0.95, alpha: 1), metal: 0.3, rough: 0.3)
            let red = pbr(UIColor(red: 0.95, green: 0.15, blue: 0.2, alpha: 1), metal: 0.3, rough: 0.3, glow: UIColor(red: 1, green: 0.1, blue: 0.1, alpha: 1), intensity: 0.4)
            let body = SCNCylinder(radius: 0.32, height: 1.1); body.radialSegmentCount = 24
            prop(body, white, at: SCNVector3(0, 0.6, 0), in: rocket)
            prop(SCNCone(topRadius: 0, bottomRadius: 0.32, height: 0.55), red, at: SCNVector3(0, 1.43, 0), in: rocket)
            let glass = pbr(UIColor(red: 0.3, green: 0.8, blue: 1, alpha: 1), metal: 0.2, rough: 0.1, glow: UIColor(red: 0.3, green: 0.8, blue: 1, alpha: 1), intensity: 1)
            prop(SCNSphere(radius: 0.13), glass, at: SCNVector3(0, 0.85, 0.27), in: rocket)
            for k in 0..<3 {
                let a = Float(k) * 2 * .pi / 3
                let fin = prop(SCNBox(width: 0.06, height: 0.4, length: 0.32, chamferRadius: 0.02), red, at: SCNVector3(0.34 * sin(a), 0.2, 0.34 * cos(a)), in: rocket)
                fin.eulerAngles.y = a
            }
            pyramidTop = rocket
            eruption = flame(at: SCNVector3(1.9, 0.35, -0.6), color: UIColor(red: 0.5, green: 0.8, blue: 1, alpha: 1), up: false)
        } else {
            // 狗屋：粉色的小房子、红屋顶、门口黑洞；突起时整座房子一跳，冒出爱心泡泡，屋顶的骨头往上弹
            let wallM = pbr(UIColor(red: 1, green: 0.78, blue: 0.55, alpha: 1), metal: 0, rough: 0.6)
            let roofM = pbr(UIColor(red: 0.95, green: 0.3, blue: 0.4, alpha: 1), metal: 0.1, rough: 0.4, glow: UIColor(red: 1, green: 0.3, blue: 0.4, alpha: 1), intensity: 0.3)
            prop(SCNBox(width: 1.5, height: 0.8, length: 1.3, chamferRadius: 0.08), wallM, at: SCNVector3(0, 0.4, 0), in: centerpiece)
            prop(SCNPyramid(width: 1.75, height: 0.6, length: 1.5), roofM, at: SCNVector3(0, 0.8, 0), in: centerpiece)
            let door = SCNMaterial(); door.lightingModel = .constant
            door.diffuse.contents = UIColor(red: 0.2, green: 0.08, blue: 0.05, alpha: 1)
            prop(SCNBox(width: 0.5, height: 0.55, length: 0.02, chamferRadius: 0.2), door, at: SCNVector3(0, 0.3, 0.66), in: centerpiece)
            let boneM = pbr(.white, metal: 0, rough: 0.3, glow: UIColor(red: 1, green: 0.95, blue: 0.8, alpha: 1), intensity: 0.6)
            let bone = SCNNode()
            bone.position = SCNVector3(1.9, 1.5, -0.6)
            table.addChildNode(bone)
            prop(SCNCapsule(capRadius: 0.08, height: 0.7), boneM, at: SCNVector3Zero, in: bone).eulerAngles.z = .pi / 2
            for x: Float in [-0.32, 0.32] { for z: Float in [-0.07, 0.07] { prop(SCNSphere(radius: 0.1), boneM, at: SCNVector3(x, 0, z), in: bone) } }
            bone.runAction(.repeatForever(.rotateBy(x: 0, y: .pi, z: 0, duration: 2)))
            pyramidTop = bone
            eruption = flame(at: SCNVector3(1.9, 1.2, -0.6), color: UIColor(red: 1, green: 0.5, blue: 0.75, alpha: 1), up: true)
        }
        // 碰撞体：一个圆柱（斜面会把球铲飞，平的面会让球停住）。算作机关，碰到时往随机方向拨一下
        let body = solid(SCNCylinder(radius: 1.0, height: 1.2), invisible, at: SCNVector3(1.9, 0.6, -0.6), restitution: 0.5, category: Self.catBumper)
        body.name = "pyramid"
        let target = solid(SCNBox(width: 1.2, height: 0.7, length: 0.16, chamferRadius: 0.04),
                           pbr(UIColor(red: 0.75, green: 0.05, blue: 0.1, alpha: 1), metal: 0.2, rough: 0.3, glow: UIColor(red: 1, green: 0.15, blue: 0.1, alpha: 1), intensity: 0.7),
                           at: SCNVector3(1.9, 0.35, 0.75), restitution: 0.7, category: Self.catTarget)
        target.name = "target"
    }

    /// 一团只在突起时喷的粒子（火箭尾焰往下，狗屋的爱心泡泡往上）
    private func flame(at p: SCNVector3, color: UIColor, up: Bool) -> SCNParticleSystem {
        let f = SCNParticleSystem()
        f.birthRate = 0
        f.particleLifeSpan = up ? 1.2 : 0.6
        f.particleSize = up ? 0.2 : 0.22
        f.particleColor = color
        f.particleColorVariation = SCNVector4(0.05, 0.1, 0.1, 0)
        f.emitterShape = SCNSphere(radius: 0.15)
        f.particleVelocity = up ? 3 : 4; f.particleVelocityVariation = 1.5
        f.emittingDirection = SCNVector3(0, up ? 1 : -1, 0); f.spreadingAngle = up ? 40 : 60
        f.acceleration = SCNVector3(0, up ? -1 : 2, 0)
        f.blendMode = .additive
        f.particleImage = Self.softDot
        f.isAffectedByGravity = false
        let n = SCNNode(); n.position = p
        n.addParticleSystem(f)
        table.addChildNode(n)
        return f
    }

    /// 中央机关突起（渲染线程调）：跳一下、亮一下，附近的球被往随机方向弹开
    private func popCenterpiece() {
        centerpiece.runAction(.sequence([.group([.moveBy(x: 0, y: 0.45, z: 0, duration: 0.08), .scale(to: 1.18, duration: 0.08)]),
                                         .wait(duration: 0.15), .group([.moveBy(x: 0, y: -0.45, z: 0, duration: 0.25), .scale(to: 1, duration: 0.25)])]))
        let rise: CGFloat = theme == .space ? 1.6 : 0.5        // 火箭窜得高一点，像发射
        pyramidTop.runAction(.sequence([.moveBy(x: 0, y: rise, z: 0, duration: theme == .space ? 0.2 : 0.08), .wait(duration: 0.15), .moveBy(x: 0, y: -rise, z: 0, duration: theme == .space ? 0.6 : 0.25)]))
        if let e = eruption {
            e.birthRate = 260
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { e.birthRate = 0 }
        }
        var kicked = false
        for ball in balls {
            let p = ball.presentation.position
            let dx = p.x - 1.9, dz = p.z + 0.6
            guard p.y < 0.8, hypot(dx, dz) < Self.popReach else { continue }
            let a = Float.random(in: 0..<(2 * .pi))
            ball.physicsBody?.applyForce(table.convertVector(SCNVector3(cos(a) * Self.popKick, 0.6, sin(a) * Self.popKick), to: nil), asImpulse: true)
            kicked = true
        }
        sound(.baffleHit)
        if kicked {
            emit(.pop)
            if Float.random(in: 0..<1) < Self.popCoinChance { emit(.bonusCoin) }
            DispatchQueue.main.async { HapticManager.shared.baffleHit() }
        }
    }

    /// 三连靶：坡道和金字塔之间一排三块立靶，打中一块倒一块；三块全倒 = 大奖 + 多球
    private func buildDropTargets() {
        for k in 0..<3 {
            let g = SCNBox(width: 0.56, height: 0.8, length: 0.16, chamferRadius: 0.04)
            // 砂岩石牌，顶上一道金边
            let m = pbr(UIColor(red: 0.93, green: 0.84, blue: 0.62, alpha: 1), metal: 0, rough: 0.6, glow: UIColor(red: 1, green: 0.85, blue: 0.5, alpha: 1), intensity: 0.18)
            let n = prop(g, m, at: SCNVector3(-0.45 + Float(k) * 0.62, 0.4, -2.3))
            prop(SCNBox(width: 0.6, height: 0.09, length: 0.2, chamferRadius: 0.03), gold, at: SCNVector3(0, 0.4, 0), in: n)
            prop(SCNBox(width: 0.3, height: 0.3, length: 0.02, chamferRadius: 0.02), gold, at: SCNVector3(0, 0.02, 0.085), in: n)
            n.name = "drop\(k)"
            drops.append(n)
        }
        setDropsStanding()
    }

    private func setDropsStanding() {
        dropDown.removeAll()
        for n in drops {
            n.removeAllActions()
            n.position.y = 0.4
            let b = staticBody(n.geometry!, restitution: 0.6, friction: 0.25, category: Self.catTarget)
            n.physicsBody = b
        }
    }

    /// 吸球洞：金字塔右后方。球滚进去被吸住一秒，再被大力吐出来
    private func buildHole() {
        let ring = prop(SCNTorus(ringRadius: 0.5, pipeRadius: 0.08), gold, at: SCNVector3(Self.hole.x, 0.06, Self.hole.z))
        _ = ring
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = UIColor(red: 0.35, green: 0.1, blue: 0.9, alpha: 1)
        holeGlow = prop(SCNCylinder(radius: 0.46, height: 0.02), m, at: SCNVector3(Self.hole.x, 0.02, Self.hole.z))
        let dark = SCNMaterial()
        dark.lightingModel = .constant
        dark.diffuse.contents = UIColor(red: 0.04, green: 0, blue: 0.1, alpha: 1)
        prop(SCNCylinder(radius: 0.3, height: 0.02), dark, at: SCNVector3(Self.hole.x, 0.03, Self.hole.z))
        holeGlow.runAction(.repeatForever(.sequence([.fadeOpacity(to: 0.45, duration: 0.6), .fadeOpacity(to: 1, duration: 0.6)])))
        let l = SCNNode()
        l.light = SCNLight()
        l.light!.type = .omni
        l.light!.color = UIColor(red: 0.6, green: 0.3, blue: 1, alpha: 1)
        l.light!.intensity = 60
        l.light!.attenuationEndDistance = 4
        l.position = SCNVector3(Self.hole.x, 1.2, Self.hole.z)
        table.addChildNode(l)
    }

    /// 1.3 下半场（hj 12-15：下部空旷、互动不够；第二版按 hj 试玩意见：转盘挪到球常走的地方、立靶改喷泉、吞球口改成嘴）
    private func buildLowerField() {
        // 转盘：贴在台面上的圆盘（不挡球），一圈灯；球滚上去时每帧给一个切向推力。放在坡道出口下方，从铁丝轨道回来的球都会经过
        let discM = pbr(theme.discColor, metal: 0.1, rough: 0.65, glow: theme.discColor, intensity: 0.06)   // hj 12-15：转盘太亮，调暗
        turntable.position = SCNVector3(Self.disc.x, 0.012, Self.disc.z)
        table.addChildNode(turntable)
        prop(SCNCylinder(radius: CGFloat(Self.discR), height: 0.02), discM, at: SCNVector3Zero, in: turntable)
        let dullGold = pbr(UIColor(red: 0.75, green: 0.55, blue: 0.2, alpha: 1), metal: 0.5, rough: 0.55)   // 哑光金：不反白光
        prop(SCNTorus(ringRadius: CGFloat(Self.discR), pipeRadius: 0.06), dullGold, at: SCNVector3(0, 0.01, 0), in: turntable)
        for k in 0..<6 {      // 六根辐条：转起来看得出在转
            let spoke = prop(SCNBox(width: CGFloat(Self.discR * 1.7), height: 0.012, length: 0.08, chamferRadius: 0), dullGold, at: SCNVector3(0, 0.014, 0), in: turntable)
            spoke.eulerAngles.y = Float(k) * .pi / 3
        }
        let lampM = pbr(UIColor(red: 1, green: 0.95, blue: 0.6, alpha: 1), metal: 0, rough: 0.3, glow: UIColor(red: 1, green: 0.9, blue: 0.4, alpha: 1), intensity: 0.4)
        for k in 0..<12 {
            let a = Float(k) * .pi / 6
            prop(SCNSphere(radius: 0.07), lampM, at: SCNVector3((Self.discR - 0.17) * cos(a), 0.03, (Self.discR - 0.17) * sin(a)), in: turntable)
        }
        prop(SCNCylinder(radius: 0.18, height: 0.06), dullGold, at: SCNVector3(0, 0.03, 0), in: turntable)
        turntable.runAction(.repeatForever(.rotateBy(x: 0, y: CGFloat(Self.discSpin), z: 0, duration: 1)))

        // 喷泉：亮色底座 + 喷嘴，球经过时喷出水柱把球冲走；两个都喷过 = 点亮救球柱
        for (k, f) in Self.fountains.enumerated() {
            let c = theme.fountainPadColors[k % theme.fountainPadColors.count]
            let pad = SCNNode()
            pad.position = SCNVector3(f.pos.x, 0, f.pos.z)
            table.addChildNode(pad)
            prop(SCNCylinder(radius: CGFloat(Self.fountainR), height: 0.03), pbr(c, metal: 0.2, rough: 0.3, glow: c, intensity: 1.1), at: SCNVector3(0, 0.016, 0), in: pad)
            prop(SCNTorus(ringRadius: CGFloat(Self.fountainR), pipeRadius: 0.06), gold, at: SCNVector3(0, 0.04, 0), in: pad)
            prop(SCNCylinder(radius: 0.09, height: 0.16), chrome, at: SCNVector3(0, 0.08, 0), in: pad)
            pad.runAction(.repeatForever(.sequence([.fadeOpacity(to: 0.65, duration: 0.45), .fadeOpacity(to: 1, duration: 0.45)])))
            fountainPads.append(pad)
            let spray = SCNParticleSystem()
            spray.birthRate = 0
            spray.particleLifeSpan = 0.7
            spray.particleSize = 0.11
            spray.particleColor = theme.fountainColor
            spray.particleColorVariation = SCNVector4(0, 0, 0.15, 0.2)
            spray.emitterShape = SCNSphere(radius: 0.08)
            spray.particleVelocity = 7; spray.particleVelocityVariation = 2
            spray.emittingDirection = SCNVector3(f.push.0 * 0.06, 1, f.push.1 * 0.06)
            spray.spreadingAngle = 18
            spray.acceleration = SCNVector3(0, -14, 0)
            spray.blendMode = .additive
            spray.particleImage = Self.softDot
            spray.isAffectedByGravity = false
            let sn = SCNNode(); sn.position = SCNVector3(f.pos.x, 0.18, f.pos.z)
            sn.addParticleSystem(spray)
            table.addChildNode(sn)
            fountainSprays.append(spray)
        }

        // 救球柱：两块挡板中间，平时藏在台面下；亮起来时升起，挡住中间掉球
        post.position = SCNVector3(Self.postPos.x, -0.95, Self.postPos.z)
        let pg = SCNCylinder(radius: 0.17, height: 0.62)
        prop(pg, chrome, at: SCNVector3(0, 0.31, 0), in: post)
        prop(SCNSphere(radius: 0.2), rubber, at: SCNVector3(0, 0.64, 0), in: post)
        table.addChildNode(post)
        let pb = SCNPhysicsBody(type: .kinematic, shape: SCNPhysicsShape(shapes: [SCNPhysicsShape(geometry: pg, options: nil)],
                                                                          transforms: [NSValue(scnMatrix4: SCNMatrix4MakeTranslation(0, 0.31, 0))]))
        pb.restitution = 0.6
        pb.categoryBitMask = Self.catBumper
        pb.contactTestBitMask = Self.catBall
        post.name = "post"
        postBody = pb
        post.physicsBody = pb

        // 右下的嘴（法老面具 / 霸王龙）：嘴前一个洞，球掉进去嘴闭上嚼一下，再张嘴往台面上方随机角度吐出去
        prop(SCNTorus(ringRadius: 0.45, pipeRadius: 0.07), gold, at: SCNVector3(Self.scoop.x, 0.06, Self.scoop.z))
        let dark = SCNMaterial(); dark.lightingModel = .constant
        dark.diffuse.contents = UIColor(red: 0.06, green: 0.01, blue: 0, alpha: 1)
        prop(SCNCylinder(radius: 0.4, height: 0.02), dark, at: SCNVector3(Self.scoop.x, 0.03, Self.scoop.z))
        let m = SCNMaterial(); m.lightingModel = .constant
        m.diffuse.contents = UIColor(red: 1, green: 0.35, blue: 0.1, alpha: 1)
        scoopGlow = prop(SCNTorus(ringRadius: 0.38, pipeRadius: 0.035), m, at: SCNVector3(Self.scoop.x, 0.05, Self.scoop.z))
        scoopGlow.runAction(.repeatForever(.sequence([.fadeOpacity(to: 0.4, duration: 0.5), .fadeOpacity(to: 1, duration: 0.5)])))
        mouthClosed = UIImage(named: theme.mouthClosedImage)
        mouthOpen = UIImage(named: theme.mouthOpenImage)
        let head = SCNNode()
        head.position = SCNVector3(Self.scoop.x, 0, Self.scoop.z - 0.55)
        head.eulerAngles.x = -0.35          // 往玩家这边仰一点，从镜头里看得到脸
        table.addChildNode(head)
        if let open = mouthOpen {
            let fm = SCNMaterial(); fm.lightingModel = .constant
            fm.diffuse.contents = open
            fm.isDoubleSided = true
            let face = prop(SCNPlane(width: 2.1, height: 2.1), fm, at: SCNVector3(0, 1.0, -0.1), in: head)   // 大一点，一眼能看到（hj：机关不明显）
            face.renderingOrder = 5
            mouthFace = face
        } else {
            // 图没到时的立体代替：主题色的半圆头、两只发光的眼睛、一块会开合的下颌
            let skin = theme == .pharaoh ? gold : pbr(theme.headColor, metal: 0.1, rough: 0.5)
            let dome = SCNSphere(radius: 0.6); dome.segmentCount = 28
            prop(dome, skin, at: SCNVector3(0, 0.55, 0), in: head).scale = SCNVector3(1, 0.85, 0.7)
            let eyeM = pbr(.white, metal: 0, rough: 0.2, glow: theme.eyeGlow, intensity: 1.5)
            for x: Float in [-0.24, 0.24] { prop(SCNSphere(radius: 0.09), eyeM, at: SCNVector3(x, 0.72, 0.36), in: head) }
            let jaw = prop(SCNBox(width: 0.8, height: 0.16, length: 0.5, chamferRadius: 0.06), skin, at: SCNVector3(0, 0.12, 0.18), in: head)
            mouthJaw = jaw
            mouthFace = head
        }
    }

    /// 嘴闭上 / 张开
    private func setMouth(open: Bool) {
        DispatchQueue.main.async { [self] in
            if let img = open ? mouthOpen : mouthClosed, mouthOpen != nil {
                mouthFace.geometry?.firstMaterial?.diffuse.contents = img
            } else if let jaw = mouthJaw {
                jaw.removeAllActions()
                jaw.runAction(.move(to: SCNVector3(0, open ? 0.12 : 0.34, 0.18), duration: 0.1))
            }
            if !open { mouthFace.runAction(.sequence([.scale(to: 1.08, duration: 0.08), .scale(to: 1, duration: 0.12)])) }
        }
    }

    private func setPost(up: Bool) {
        post.removeAllActions()
        post.runAction(.move(to: SCNVector3(Self.postPos.x, up ? 0 : -0.95, Self.postPos.z), duration: up ? 0.18 : 0.25))
    }

    private func makeBall() -> SCNNode {
        let g = SCNSphere(radius: Self.ballR)
        g.segmentCount = 32
        // 球自己带一点白光（hj 11-29：上方灯太亮时看不清球），在哪块图案上都压得住
        g.firstMaterial = pbr(UIColor(white: 0.97, alpha: 1), metal: 1, rough: 0.1, glow: .white, intensity: 0.35)
        let ball = SCNNode(geometry: g)
        let b = SCNPhysicsBody(type: .dynamic, shape: SCNPhysicsShape(geometry: g, options: nil))
        b.mass = 1
        b.restitution = 0.45
        b.friction = 0.15
        b.rollingFriction = 0.02
        b.damping = 0.02
        b.angularDamping = 0.1
        b.categoryBitMask = Self.catBall
        b.collisionBitMask = Self.catBall | Self.catTable | Self.catBumper | Self.catTarget
        b.contactTestBitMask = Self.catBumper | Self.catTarget
        b.continuousCollisionDetectionThreshold = Self.ballR
        ball.physicsBody = b
        table.addChildNode(ball)
        return ball
    }

    private func place(_ ball: SCNNode, at p: SCNVector3, velocity v: SCNVector3 = SCNVector3Zero) {
        ball.physicsBody?.clearAllForces()
        ball.physicsBody?.angularVelocity = SCNVector4Zero
        ball.position = p
        ball.physicsBody?.resetTransform()
        ball.physicsBody?.velocity = table.convertVector(v, to: nil)
    }

    private var shotIndex = 0
    private func resetBall(_ ball: SCNNode) {
        place(ball, at: SCNVector3(4.6, Float(Self.ballR) + 0.02, 8.6))
        // 调试：-protoRampShot 每次都从左挡板那里朝坡道口打一球，力度轮流换（检查坡道和铁丝轨道走不走得通）
        if args.contains("-protoRampShot") {
            let speeds: [Float] = [20, 23, 26, 29]
            let v = speeds[shotIndex % speeds.count]
            shotIndex += 1
            place(ball, at: SCNVector3(-1.6, Float(Self.ballR) + 0.02, 6.5), velocity: SCNVector3(0, 0, -v))
            if logging { print("PB SHOT v=\(v)") }
        }
    }

    /// 切到后台 / 打开设置时停住（物理和动画一起停）
    func setPaused(_ paused: Bool) { scene.isPaused = paused }

    /// 发射道里有球等着发（渲染线程每帧更新，主线程读）
    private(set) var ballWaiting = true

    /// 发射（主线程调）：球在发射轨道里才有用，0.3 秒内有效
    func launch() { launchAsked = CACurrentMediaTime() }

    private func buildLightsAndCamera() {
        let cam = SCNCamera()
        cam.fieldOfView = 58
        cam.projectionDirection = .vertical
        cam.zNear = 0.5; cam.zFar = 120
        cam.wantsHDR = true
        cam.bloomIntensity = 0.25; cam.bloomThreshold = 1.0; cam.bloomBlurRadius = 4
        cam.exposureOffset = 0.25
        cam.wantsExposureAdaptation = false
        cam.vignettingIntensity = 0.25; cam.vignettingPower = 1.0
        cameraNode.camera = cam
        cameraNode.position = camPos
        cameraNode.look(at: camLook)
        scene.rootNode.addChildNode(cameraNode)
        // 亮场：环境光给足，再一盏从左后上方打下来的聚光灯出影子
        let amb = SCNNode(); amb.light = SCNLight(); amb.light!.type = .ambient; amb.light!.intensity = 420
        scene.rootNode.addChildNode(amb)
        let spot = SCNNode(); spot.light = SCNLight()
        spot.light!.type = .spot
        spot.light!.intensity = 1100
        spot.light!.spotInnerAngle = 60; spot.light!.spotOuterAngle = 110
        spot.light!.castsShadow = true
        spot.light!.shadowRadius = 5
        spot.light!.shadowColor = UIColor.black.withAlphaComponent(0.55)
        spot.light!.shadowMapSize = CGSize(width: 2048, height: 2048)
        spot.position = SCNVector3(-6, 20, -4)
        spot.look(at: SCNVector3(0, 0, 1))
        scene.rootNode.addChildNode(spot)
        scene.lightingEnvironment.contents = PusherScene3D.sharedCasinoEnvironment
        scene.lightingEnvironment.intensity = 1.5
    }

    // MARK: 每帧：挡板、掉球、发射、吸球洞、多球、自动打
    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        let wallTime = time
        let dt = Float(min(1.0 / 30, max(1.0 / 240, wallTime - lastTime))) * speed
        lastTime = wallTime
        clock += Double(dt)
        let time = clock

        #if DEBUG
        // 调试：-protoMultiball 一直保持三个球在台面上（录宣传视频用，不出大奖字样）
        if args.contains("-protoMultiball"), balls.count < 3, time > 2 { pendingMultiball = true }
        #endif
        // 多球大奖：再放两个球，从拱顶下面掉进蘑菇柱区
        if pendingMultiball {
            pendingMultiball = false
            for x: Float in [-0.2, 1.8] where balls.count < 3 {
                let b = makeBall()
                place(b, at: SCNVector3(x, Float(Self.ballR) + 0.02, -8.4), velocity: SCNVector3(Float.random(in: -2...2), 0, 3))
                balls.append(b)
            }
        }
        if resetDropsAt > 0, time > resetDropsAt { resetDropsAt = 0; setDropsStanding() }

        // 吸球洞里的球：按住不动，到时间往下吐
        if let h = held {
            if time > h.until {
                place(h.ball, at: SCNVector3(Self.hole.x, Float(Self.ballR) + 0.02, Self.hole.z + 0.3), velocity: SCNVector3(Float.random(in: -1.5...0.5), 0, 15))
                held = nil
                holeReady = time + 1.5
                sound(.pkLaunch)
            } else {
                place(h.ball, at: SCNVector3(Self.hole.x, Float(Self.ballR) + 0.02, Self.hole.z))
            }
        }

        // 吞球口里的球：停 0.8 秒，朝左挡板吐出去（给玩家一个好接的球）
        if let h = scoopHeld {
            if time > h.until {
                place(h.ball, at: SCNVector3(Self.scoop.x - 0.45, Float(Self.ballR) + 0.02, Self.scoop.z - 0.5), velocity: Self.mouthEject())
                setMouth(open: true)
                scoopHeld = nil
                scoopReady = time + 1.5
                sound(.pkLaunch)
            } else {
                place(h.ball, at: SCNVector3(Self.scoop.x, Float(Self.ballR) + 0.02, Self.scoop.z))
            }
        }
        // 救球柱：时间到或者救过一次（稍等让球先弹走）就落下
        if postUntil > 0, time > postUntil { postUntil = 0; setPost(up: false) }
        if postDropAt > 0, time > postDropAt { postDropAt = 0; postUntil = 0; setPost(up: false) }

        deflector.eulerAngles.y = Self.deflectorAngle(at: time)
        if time > nextPopAt {
            nextPopAt = time + Double.random(in: Self.popEvery)
            popCenterpiece()
        }

        var drained: [SCNNode] = []
        var waiting = false
        for ball in balls {
            let id = ObjectIdentifier(ball)
            let p = ball.presentation.position            // 台面坐标
            let v = table.convertVector(ball.physicsBody?.velocity ?? SCNVector3Zero, from: nil)
            // 掉进挡板中间，或者不知怎么飞出去了
            if (p.z > 9.2 && p.x < 4.1) || p.y < -2 || abs(p.x) > 6 {
                if logging { print(String(format: "PB DRAIN x=%.2f z=%.2f", p.x, p.z)) }
                drained.append(ball)
                continue
            }
            let inLane = p.x > 4.25 && p.z > 6.5
            if inLane && abs(v.z) < 0.6 { waiting = true }
            if inLane && abs(v.z) < 0.6 && !turnPaid && demo && time - lastWant > 1 {
                lastWant = time
                DispatchQueue.main.async { self.onWantsTurn?() }
            }
            if inLane && abs(v.z) < 0.6 && turnPaid && (wallTime - launchAsked < 0.3 || freeRelaunch || (demo && time - lastLaunch > 1.5)) {
                freeRelaunch = false
                let k: Float = 27 + Float.random(in: -1.2...1.6)
                ball.physicsBody?.applyForce(table.convertVector(SCNVector3(0, 0, -k), to: nil), asImpulse: true)
                lastLaunch = time
                launchAsked = 0
                if logging { print("PB LAUNCH") }
                sound(.pkLaunch)
            }
            // 吸球洞
            if held == nil, time > holeReady, p.y < 0.5, hypot(p.x - Self.hole.x, p.z - Self.hole.z) < 0.5 {
                held = (ball, time + 1.0)
                emit(.hole)
                sound(.winSmall)
                DispatchQueue.main.async { HapticManager.shared.fruitLit() }
                if logging { print("PB HOLE") }
            }
            // 转盘：球在盘上就顺着盘转的方向推一把；每次滚上盘记一次
            let ddx = p.x - Self.disc.x, ddz = p.z - Self.disc.z
            // 进盘按半径算、出盘多留 0.15 的余量：球在盘边抖动时不会一直重复记分
            let onIt = p.y < 0.5 && hypot(ddx, ddz) < Self.discR + (onDisc.contains(id) ? 0.15 : 0)
            if onIt {
                let t = Self.discTangent(dx: ddx, dz: ddz)
                ball.physicsBody?.applyForce(table.convertVector(SCNVector3(t.0 * Self.discPush * dt, 0, t.1 * Self.discPush * dt), to: nil), asImpulse: true)
            }
            if onIt != onDisc.contains(id) {
                if onIt { onDisc.insert(id); emit(.spinner); sound(.coinDrop) } else { onDisc.remove(id) }
            }
            // 喷泉：球经过就喷水，把球冲到另一条路上
            for (k, f) in Self.fountains.enumerated() where time > fountainReady[k] && p.y < 0.6 && hypot(p.x - f.pos.x, p.z - f.pos.z) < Self.fountainR {
                fountainReady[k] = time + 0.9
                let j = Float.random(in: 0.85...1.2)
                ball.physicsBody?.applyForce(table.convertVector(SCNVector3(f.push.0 * j, 0.8, f.push.1 * j), to: nil), asImpulse: true)
                let spray = fountainSprays[k]
                spray.birthRate = 420
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { spray.birthRate = 0 }
                emit(.fountain)
                if Float.random(in: 0..<1) < Self.fountainCoinChance { emit(.bonusCoin) }
                sound(.fruitLit)
                DispatchQueue.main.async { HapticManager.shared.fruitLit() }
                fountainHit.insert(k)
                if fountainHit.count == 2 {
                    fountainHit.removeAll()
                    postUntil = clock + Self.postLitTime
                    postDropAt = 0
                    setPost(up: true)
                    emit(.postLit)
                }
            }
            // 右下的嘴
            if scoopHeld == nil, held?.ball !== ball, time > scoopReady, p.y < 0.5, hypot(p.x - Self.scoop.x, p.z - Self.scoop.z) < 0.42 {
                scoopHeld = (ball, time + 1.0)
                emit(.scoop)
                if Float.random(in: 0..<1) < Self.mouthCoinChance { emit(.bonusCoin) }
                setMouth(open: false)
                sound(.winSmall)
                DispatchQueue.main.async { HapticManager.shared.fruitLit() }
                if logging { print("PB SCOOP") }
            }
            // 球卡住了（不在发射轨道里、没被洞吸着，却 1.5 秒几乎不动）：往下推一把
            let speed = (v.x * v.x + v.y * v.y + v.z * v.z).squareRoot()
            if !inLane && held?.ball !== ball && scoopHeld?.ball !== ball && speed < 0.25 {
                if slowSince[id] == nil { slowSince[id] = time }
                if let t0 = slowSince[id], time - t0 > 1.5 {
                    if logging { print(String(format: "PB STUCK x=%.2f y=%.2f z=%.2f", p.x, p.y, p.z)) }
                    ball.physicsBody?.applyForce(SCNVector3(Float.random(in: -1.5...1.5), 1.5, p.y > 1 ? 7 : 3), asImpulse: true)   // 停在坡道顶上的推重一点，让它滚回坡道
                    slowSince[id] = nil
                }
            } else { slowSince[id] = nil }
            // 走完铁丝轨道
            let rail = p.y > 0.95 && p.x < -2.4
            if rail != onRail.contains(id) {
                if rail { onRail.insert(id) } else {
                    onRail.remove(id)
                    if p.z > 1 { emit(.ramp); sound(.fruitLit); DispatchQueue.main.async { HapticManager.shared.fruitLit() } }
                }
                if logging { print(rail ? "PB RAIL on" : String(format: "PB RAIL off x=%.2f y=%.2f z=%.2f", p.x, p.y, p.z)) }
            }
            if demo {
                // 自动打：球落到挡板外半截上方就拍一下（0.2 秒后放下），不按住
                for f in [flipperL, flipperR] where !f.pressed && time > f.botCooldown && p.y < 0.9 {
                    let (a, h) = f.local(p)
                    if a > 0.75, a < 1.7, h > 0, h < 0.85 {
                        if Float.random(in: 0..<1) < botSkill {
                            f.botPressAt = time + (botSkill < 1 ? Double.random(in: 0...0.12) : 0)
                            f.botCooldown = time + 0.6
                        } else {
                            f.botCooldown = time + 0.7      // 这次没反应过来
                        }
                    }
                }
            }
            if logging, ball === balls.first, time - lastLog > 0.1 {
                lastLog = time
                print(String(format: "PB %.1f  %.2f %.2f %.2f  v %.1f %.1f %.1f", time, p.x, p.y, p.z, v.x, v.y, v.z))
            }
        }
        ballWaiting = waiting
        if demo {
            for f in [flipperL, flipperR] {
                if f.botPressAt > 0, time >= f.botPressAt {
                    f.botPressAt = 0
                    f.pressed = true
                    f.pressedAt = wallTime
                    f.botRelease = time + 0.2
                } else if f.pressed && time > f.botRelease { f.pressed = false }
            }
        }
        // 掉下去的球：多出来的直接拿走，最后一个回发射轨道
        for ball in drained {
            if balls.count > 1 {
                balls.removeAll { $0 === ball }
                slowSince[ObjectIdentifier(ball)] = nil
                onRail.remove(ObjectIdentifier(ball))
                if held?.ball === ball { held = nil }
                if scoopHeld?.ball === ball { scoopHeld = nil }
                onDisc.remove(ObjectIdentifier(ball))
                ball.removeFromParentNode()
            } else {
                resetBall(ball)
                if turnPaid && !savedThisTurn && time - lastLaunch < RampTableRules.ballSaveTime {
                    // 保球：刚发出去就掉了，免费还一颗，自动再发
                    savedThisTurn = true
                    freeRelaunch = true
                    emit(.ballSaved)
                } else if turnPaid {
                    turnPaid = false
                    savedThisTurn = false
                    DispatchQueue.main.async { self.onTurnEnd?() }
                }
            }
        }
        stepFlipper(flipperL, dt: dt, time: wallTime)
        stepFlipper(flipperR, dt: dt, time: wallTime)
    }

    // MARK: 碰撞：蘑菇柱弹开、弹射导轨、三连靶、金字塔的靶子
    func physicsWorld(_ world: SCNPhysicsWorld, didBegin contact: SCNPhysicsContact) {
        let aIsBall = contact.nodeA.physicsBody?.categoryBitMask == Self.catBall
        let ball = aIsBall ? contact.nodeA : contact.nodeB, other = aIsBall ? contact.nodeB : contact.nodeA
        guard let name = other.name, ball.physicsBody?.categoryBitMask == Self.catBall else { return }
        if name.hasPrefix("bumper"), let k = Int(name.dropFirst(6)) {
            let c = other.presentation.position, p = ball.presentation.position
            let dx = p.x - c.x, dz = p.z - c.z, l = max(0.01, hypot(dx, dz))
            ball.physicsBody?.applyForce(table.convertVector(SCNVector3(dx / l * 8, 0, dz / l * 8), to: nil), asImpulse: true)
            let cap = bumperCaps[k]
            cap.removeAllActions()
            cap.runAction(.sequence([.moveBy(x: 0, y: -0.16, z: 0, duration: 0.03), .moveBy(x: 0, y: 0.16, z: 0, duration: 0.1)]))
            // 撞一下，柱顶的灯猛亮一下再暗回去
            let light = bumperLights[k]
            light.removeAllActions()
            light.runAction(.customAction(duration: 0.3) { n, t in n.light?.intensity = 45 + 380 * (1 - t / 0.3) })
            sound(.baffleHit)
            DispatchQueue.main.async { HapticManager.shared.baffleHit() }
            emit(.bumper)
        } else if name.hasPrefix("sling"), contact.collisionImpulse > 4.5 {
            let nx: Float = name == "slingL" ? 0.878 : -0.878
            ball.physicsBody?.applyForce(table.convertVector(SCNVector3(nx * 7, 0, -0.479 * 7), to: nil), asImpulse: true)
            other.removeAllActions()
            other.runAction(.sequence([.scale(to: 1.06, duration: 0.03), .scale(to: 1, duration: 0.1)]))
            emit(.sling)
            sound(.baffleHit)
            DispatchQueue.main.async { HapticManager.shared.baffleHit() }
        } else if name.hasPrefix("drop"), let k = Int(name.dropFirst(4)), !dropDown.contains(k) {
            dropDown.insert(k)
            other.physicsBody = nil
            other.runAction(.moveBy(x: 0, y: -0.78, z: 0, duration: 0.12))
            sound(.slotStop)
            DispatchQueue.main.async { HapticManager.shared.fruitLit() }
            if dropDown.count == 3 {
                // 三块全倒：大奖 + 多球，两秒半后靶子重新立起来
                emit(.dropsComplete)
                pendingMultiball = true
                resetDropsAt = clock + 2.5
                sound(.jackpot)
                if logging { print("PB JACKPOT") }
            } else {
                emit(.drop)
            }
        } else if name == "pyramid", contact.collisionImpulse > 2 {
            // 平时碰到中央机关：往随机方向拨一下（落点每次不一样）
            let a = Float.random(in: 0..<(2 * .pi))
            ball.physicsBody?.applyForce(table.convertVector(SCNVector3(cos(a) * 3.5, 0, sin(a) * 3.5), to: nil), asImpulse: true)
        } else if name == "post", postUntil > 0, postDropAt == 0 {
            // 救下来：往台面上方弹一把，0.4 秒后落下（每次点亮救一球）
            ball.physicsBody?.applyForce(table.convertVector(SCNVector3(0, 0, -9), to: nil), asImpulse: true)
            postDropAt = clock + 0.4
            emit(.postSave)
            sound(.baffleHit)
            DispatchQueue.main.async { HapticManager.shared.baffleHit() }
        } else if name == "target" {
            emit(.target)
            pyramidTop.removeAllActions()
            pyramidTop.runAction(.sequence([.moveBy(x: 0, y: 0.9, z: 0, duration: 0.18), .wait(duration: 0.5), .moveBy(x: 0, y: -0.9, z: 0, duration: 0.35)]))
            sound(.fruitLit)
            DispatchQueue.main.async { HapticManager.shared.fruitLit() }
        }
    }
}

/// 新弹珠台的画面：全屏 3D + 左右半屏按住抬挡板（右半屏顺带发球）+ 右下角发射 + 顶上金币、任务和得分
struct RampTableView: View {
    var onExit: () -> Void
    @StateObject private var game: RampTableGame
    init(theme: PinballTheme = .pharaoh, onExit: @escaping () -> Void) {
        self.onExit = onExit
        _game = StateObject(wrappedValue: RampTableGame(theme: theme))
    }
    @ObservedObject private var gameState = GameState.shared
    @ObservedObject private var ads = AdsManager.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var showAdUnavailableHint = false
    @State private var showSettings = false

    var body: some View {
        ZStack {
            RampTableSceneView(table: game.scene).ignoresSafeArea()
            if game.banner?.big == true {
                Fireworks().blendMode(.plusLighter).allowsHitTesting(false).ignoresSafeArea()
            }
            FlipperTouchView(table: game.scene, onLaunch: { game.launchTapped() })
                .ignoresSafeArea()
                .accessibilityIdentifier("rampTable")
            if let banner = game.banner {
                Text(verbatim: banner.text)
                    .font(.system(size: banner.big ? 36 : 26, weight: .black, design: .rounded))
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.6)
                    .lineLimit(2)
                    .foregroundStyle(LinearGradient(colors: [.white, ArtPalette.goldLight, ArtPalette.gold], startPoint: .top, endPoint: .bottom))
                    .shadow(color: .black, radius: 2).shadow(color: .orange, radius: 12)
                    .padding(.horizontal, 20)
                    .id(banner.id)
                    .transition(.asymmetric(insertion: .scale(scale: 0.3).combined(with: .opacity), removal: .opacity))
                    .offset(y: -90)
                    .allowsHitTesting(false)
            }
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    LobbyBackButton {
                        leave()
                        onExit()
                    }
                    CoinBalanceView(coins: gameState.availableCoins, height: 30, width: 118)
                    Spacer(minLength: 0)
                    if ads.adsEnabled {
                        AdHUDButton(ads: ads, gameState: gameState, showUnavailableHint: $showAdUnavailableHint)
                            .frame(width: AdHUDButton.size.width, height: AdHUDButton.size.height)
                    }
                    SettingsButton { showSettings = true }
                }
                .frame(height: 36)
                .padding(.horizontal, 10).padding(.top, 4)
                // 得分 + 当前任务
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: game.rules.mission.title(progress: game.rules.missionProgress))
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .foregroundColor(.white.opacity(0.92))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .accessibilityIdentifier("rampMission")
                    Spacer(minLength: 6)
                    Text(verbatim: game.rules.score.formatted())
                        .font(.system(size: 24, weight: .black, design: .monospaced))
                        .foregroundColor(ArtPalette.goldLight)
                        .shadow(color: .orange.opacity(0.8), radius: 6)
                        .contentTransition(.numericText())
                        .accessibilityIdentifier("rampScore")
                }
                .padding(.horizontal, 12).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.45)))
                .padding(.horizontal, 10)
                .allowsHitTesting(false)
                Spacer()
                HStack(alignment: .bottom) {
                    // 左下角：没币的提示，或者上一球换到的金币，或者一球多少钱
                    Group {
                        if game.outOfCoins {
                            if ads.adsEnabled { Text("Not enough coins. Watch an ad for +50!") } else { Text("Not enough coins") }
                        } else if let win = game.lastWin, !game.rules.turnActive {
                            Text("You win \(win)!")
                        } else if !game.rules.turnActive {
                            Text("1 coin per ball")
                        }
                    }
                    .font(.system(size: 16, weight: .black, design: .rounded))
                    .foregroundColor(ArtPalette.goldLight)
                    .shadow(color: .black, radius: 2)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .padding(.leading, 18).padding(.bottom, 30)
                    .allowsHitTesting(false)
                    Spacer()
                    Button { game.launchTapped() } label: {
                        Text("LAUNCH")
                            .font(.system(size: 16, weight: .black, design: .rounded))
                            .foregroundColor(Color(red: 0.25, green: 0.1, blue: 0))
                            .padding(.horizontal, 18).padding(.vertical, 12)
                            .background(Capsule().fill(LinearGradient(colors: [ArtPalette.goldLight, ArtPalette.gold, ArtPalette.goldDeep], startPoint: .top, endPoint: .bottom)))
                            .overlay(Capsule().stroke(ArtPalette.outline, lineWidth: 1.5))
                    }
                    .accessibilityIdentifier("rampLaunch")
                    .padding(.trailing, 16).padding(.bottom, 20)
                }
            }
        }
        .background(Color.black.ignoresSafeArea())
        .defersSystemGestures(on: .bottom)
        .animation(.spring(response: 0.25, dampingFraction: 0.55), value: game.banner)
        .animation(.easeOut(duration: 0.2), value: game.rules.score)
        .sheet(isPresented: $showSettings) { SettingsView() }
        .onChange(of: showSettings) { game.scene.setPaused($0) }
        .onChange(of: scenePhase) { phase in
            game.scene.setPaused(phase != .active || showSettings)
            if phase == .background { leave() }
        }
        .onChange(of: gameState.availableCoins) { _ in game.clearOutOfCoins() }
        .onDisappear { leave() }
    }

    private func leave() {
        game.settle()
        gameState.saveNow()
    }
}

/// 挡板的触摸层：UIKit 原生多点触摸，手指一落下就抬板（SwiftUI 的手势有判定延迟，两指同时按还会互相抢）。
/// 左半屏 = 左挡板，右半屏 = 右挡板；右半屏按下时如果球在发射轨道里，顺带发球
struct FlipperTouchView: UIViewRepresentable {
    let table: RampTableScene
    var onLaunch: () -> Void
    func makeUIView(context: Context) -> TouchPad {
        let v = TouchPad()
        v.table = table
        v.onLaunch = onLaunch
        v.isMultipleTouchEnabled = true
        v.isExclusiveTouch = false
        v.backgroundColor = .clear
        return v
    }
    func updateUIView(_ uiView: TouchPad, context: Context) { uiView.onLaunch = onLaunch }

    final class TouchPad: UIView {
        weak var table: RampTableScene?
        var onLaunch: (() -> Void)?
        private var sides: [UITouch: Bool] = [:]
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            for t in touches {
                let left = t.location(in: self).x < bounds.midX
                sides[t] = left
                table?.setFlipper(left: left, up: true)
                if !left, table?.ballWaiting == true { onLaunch?() }
            }
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { release(touches) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { release(touches) }
        private func release(_ touches: Set<UITouch>) {
            for t in touches {
                guard let left = sides.removeValue(forKey: t) else { continue }
                if !sides.values.contains(left) { table?.setFlipper(left: left, up: false) }
            }
        }
    }
}

struct RampTableSceneView: UIViewRepresentable {
    let table: RampTableScene
    func makeUIView(context: Context) -> SCNView {
        let v = SCNView()
        v.scene = table.scene
        v.pointOfView = table.cameraNode
        v.delegate = table
        v.isPlaying = true
        v.rendersContinuously = true
        v.preferredFramesPerSecond = 60
        v.antialiasingMode = .multisampling4X
        v.backgroundColor = .black
        v.isUserInteractionEnabled = false
        return v
    }
    func updateUIView(_ uiView: SCNView, context: Context) {}
}
