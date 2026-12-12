import AppKit
import SceneKit
import QuartzCore
import simd

/// First-person "neon tunnel" runner rendered in real time.
/// The world is generated procedurally, so it runs as long as you want without
/// video compression, and stereo disparity stays small and clean.
final class GameView: NSView {
    private let leftView = SCNView()
    private let rightView = SCNView()
    private let scene = SCNScene()
    private var leftCamera = SCNNode()
    private var rightCamera = SCNNode()
    private let tracker: HeadTracker
    private var timer: Timer?
    private var lastTime = CACurrentMediaTime()

    private var travel: Float = 0
    private let speed: Float = 9.0
    private var eyeSeparation: Float = 0.045

    private let ringSpacing: Float = 4.0
    private let ringCount = 26
    private let obstacleSpacing: Float = 13.0
    private let obstacleCount = 8

    private var rings: [SCNNode] = []
    private var obstacles: [SCNNode] = []
    private var stars: [SCNNode] = []

    init(tracker: HeadTracker) {
        self.tracker = tracker
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor

        buildScene()

        for view in [leftView, rightView] {
            view.scene = scene
            view.backgroundColor = .black
            view.antialiasingMode = .multisampling2X
            view.preferredFramesPerSecond = 60
            view.isPlaying = true
            view.rendersContinuously = true
        }
        leftView.pointOfView = leftCamera
        rightView.pointOfView = rightCamera
        addSubview(leftView)
        addSubview(rightView)
        updateFrame(dt: 0)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        let half = bounds.width / 2
        leftView.frame = NSRect(x: 0, y: 0, width: half, height: bounds.height)
        rightView.frame = NSRect(x: half, y: 0, width: half, height: bounds.height)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stop() } else { start() }
    }

    func start() {
        guard timer == nil else { return }
        lastTime = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func adjustEyeSeparation(_ delta: Float) {
        eyeSeparation = min(0.09, max(0.0, eyeSeparation + delta))
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = Float(min(max(now - lastTime, 0.001), 0.05))
        lastTime = now
        updateFrame(dt: dt)
    }

    private func updateFrame(dt: Float) {
        travel += speed * dt
        let cameraZ = CGFloat(-travel)

        // Recycle scenery around the camera.
        for ring in rings where ring.position.z > cameraZ + 8 {
            ring.position.z -= CGFloat(ringCount) * CGFloat(ringSpacing)
        }
        for (index, obstacle) in obstacles.enumerated() where obstacle.position.z > cameraZ + 8 {
            obstacle.position.z -= CGFloat(obstacleCount) * CGFloat(obstacleSpacing)
            obstacle.position.x = CGFloat(Float.random(in: -2.1...2.1))
            obstacle.position.y = CGFloat(Float.random(in: 0.7...2.6))
            let material = obstacle.geometry?.firstMaterial
            material?.emission.contents = index % 2 == 0
                ? NSColor(calibratedRed: 1.0, green: 0.35, blue: 0.15, alpha: 1)
                : NSColor(calibratedRed: 1.0, green: 0.75, blue: 0.15, alpha: 1)
        }
        for star in stars where star.position.z > cameraZ + 10 {
            star.position.z -= 140
        }

        // Head look: yaw/pitch only, no roll.
        var forward = tracker.relativeOrientation().act(simd_float3(0, 0, -1))
        forward.y = max(-0.55, min(0.55, forward.y))
        let length = simd_length(forward)
        forward = length > 1e-5 ? forward / length : simd_float3(0, 0, -1)
        let rotation = simd_quatf(from: simd_float3(0, 0, -1), to: forward)
        let offset = rotation.act(simd_float3(eyeSeparation / 2, 0, 0))

        let position = simd_float3(0, 1.6, -travel)
        leftCamera.simdPosition = position - offset
        rightCamera.simdPosition = position + offset
        leftCamera.simdOrientation = rotation
        rightCamera.simdOrientation = rotation
    }

    // MARK: - Scene

    private func buildScene() {
        scene.background.contents = NSColor.black
        scene.fogStartDistance = 26
        scene.fogEndDistance = 95
        scene.fogColor = NSColor.black

        leftCamera.camera = SCNCamera()
        leftCamera.camera?.fieldOfView = 64
        leftCamera.camera?.zNear = 0.05
        leftCamera.camera?.zFar = 220
        rightCamera.camera = SCNCamera()
        rightCamera.camera?.fieldOfView = 64
        rightCamera.camera?.zNear = 0.05
        rightCamera.camera?.zFar = 220
        leftCamera.camera?.wantsHDR = true
        rightCamera.camera?.wantsHDR = true
        scene.rootNode.addChildNode(leftCamera)
        scene.rootNode.addChildNode(rightCamera)

        // Grid floor.
        let floor = SCNFloor()
        floor.reflectivity = 0.0
        let floorMaterial = SCNMaterial()
        floorMaterial.diffuse.contents = gridTexture()
        floorMaterial.diffuse.wrapS = .repeat
        floorMaterial.diffuse.wrapT = .repeat
        floorMaterial.diffuse.contentsTransform = SCNMatrix4MakeScale(8, 8, 1)
        floorMaterial.lightingModel = .constant
        floor.materials = [floorMaterial]
        let floorNode = SCNNode(geometry: floor)
        floorNode.position = SCNVector3(0, 0, 0)
        scene.rootNode.addChildNode(floorNode)

        // Glowing rings.
        for index in 0..<ringCount {
            let ring = SCNTorus(ringRadius: 3.1, pipeRadius: 0.045)
            let material = SCNMaterial()
            material.diffuse.contents = NSColor.black
            material.emission.contents = index % 3 == 0
                ? NSColor(calibratedRed: 1.0, green: 0.2, blue: 0.55, alpha: 1)
                : NSColor(calibratedRed: 0.1, green: 0.75, blue: 1.0, alpha: 1)
            ring.materials = [material]
            let node = SCNNode(geometry: ring)
            node.position = SCNVector3(0, 1.6, CGFloat(-Float(index + 1) * ringSpacing))
            node.eulerAngles = SCNVector3(CGFloat.pi / 2, 0, 0)
            scene.rootNode.addChildNode(node)
            rings.append(node)
        }

        // Obstacles at random lanes.
        for index in 0..<obstacleCount {
            let box = SCNBox(width: 0.5, height: 0.5, length: 0.5, chamferRadius: 0.05)
            let material = SCNMaterial()
            material.diffuse.contents = NSColor.black
            material.emission.contents = index % 2 == 0
                ? NSColor(calibratedRed: 1.0, green: 0.35, blue: 0.15, alpha: 1)
                : NSColor(calibratedRed: 1.0, green: 0.75, blue: 0.15, alpha: 1)
            box.materials = [material]
            let node = SCNNode(geometry: box)
            node.position = SCNVector3(CGFloat(Float.random(in: -2.1...2.1)),
                                       CGFloat(Float.random(in: 0.7...2.6)),
                                       CGFloat(-Float(index + 1) * obstacleSpacing + 5))
            scene.rootNode.addChildNode(node)
            obstacles.append(node)
        }

        // Distant stars give a slow parallax layer.
        for _ in 0..<80 {
            let sphere = SCNSphere(radius: 0.035)
            let material = SCNMaterial()
            material.diffuse.contents = NSColor.black
            material.emission.contents = NSColor(calibratedWhite: 0.85, alpha: 1)
            sphere.materials = [material]
            let node = SCNNode(geometry: sphere)
            node.position = SCNVector3(CGFloat(Float.random(in: -35...35)),
                                       CGFloat(Float.random(in: 0...22)),
                                       CGFloat(Float.random(in: -150 ... -10)))
            scene.rootNode.addChildNode(node)
            stars.append(node)
        }

        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.intensity = 220
        let ambientNode = SCNNode()
        ambientNode.light = ambient
        scene.rootNode.addChildNode(ambientNode)
    }

    private func gridTexture() -> NSImage {
        let size = 1024
        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()
        NSColor(calibratedRed: 0.005, green: 0.012, blue: 0.03, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: size, height: size).fill()
        let path = NSBezierPath()
        let cells = 16
        for index in 0...cells {
            let position = CGFloat(index) * CGFloat(size) / CGFloat(cells)
            path.move(to: NSPoint(x: position, y: 0))
            path.line(to: NSPoint(x: position, y: CGFloat(size)))
            path.move(to: NSPoint(x: 0, y: position))
            path.line(to: NSPoint(x: CGFloat(size), y: position))
        }
        NSColor(calibratedRed: 0.05, green: 0.3, blue: 0.5, alpha: 0.9).setStroke()
        path.lineWidth = 2
        path.stroke()
        image.unlockFocus()
        return image
    }
}
