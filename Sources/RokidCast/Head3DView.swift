import AppKit
import SceneKit
import simd

/// SBS stereo view of a 3D object, with the camera driven by head orientation.
final class Head3DView: NSView {
    private let leftView = SCNView()
    private let rightView = SCNView()
    private var leftCamera = SCNNode()
    private var rightCamera = SCNNode()
    private let tracker: HeadTracker
    private var timer: Timer?

    private let center = simd_float3(0, 0.15, 0)
    private let distance: Float = 4.9
    private let eyeOffset: Float = 0.05

    init(tracker: HeadTracker) {
        self.tracker = tracker
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor

        let left = makeScene()
        leftView.scene = left.0
        leftCamera = left.1
        leftView.pointOfView = leftCamera
        configure(leftView)

        let right = makeScene()
        rightView.scene = right.0
        rightCamera = right.1
        rightView.pointOfView = rightCamera
        configure(rightView)

        addSubview(leftView)
        addSubview(rightView)
        updateCameras()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        let half = bounds.width / 2
        leftView.frame = NSRect(x: 0, y: 0, width: half, height: bounds.height)
        rightView.frame = NSRect(x: half, y: 0, width: half, height: bounds.height)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            stop()
        } else {
            start()
        }
    }

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.updateCameras()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func configure(_ view: SCNView) {
        view.backgroundColor = .black
        view.antialiasingMode = .multisampling2X
        view.preferredFramesPerSecond = 60
        view.isPlaying = true
        view.rendersContinuously = true
    }

    private func updateCameras() {
        let direction = tracker.direction()
        let up = simd_float3(0, 1, 0)
        var right = simd_cross(direction, up)
        if simd_length(right) < 1e-4 { right = simd_float3(1, 0, 0) }
        right = simd_normalize(right)

        let base = center + direction * distance
        for (camera, sign) in [(leftCamera, Float(-1)), (rightCamera, Float(1))] {
            let eye = base + right * (sign * eyeOffset)
            camera.position = SCNVector3(eye.x, eye.y, eye.z)
            camera.look(at: SCNVector3(center.x, center.y, center.z),
                        up: SCNVector3(0, 1, 0),
                        localFront: SCNVector3(0, 0, -1))
        }
    }

    private func gridTexture() -> NSImage {
        let size = 1024
        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()
        NSColor(calibratedRed: 0.008, green: 0.015, blue: 0.035, alpha: 1).setFill()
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
        NSColor(calibratedRed: 0.08, green: 0.26, blue: 0.42, alpha: 0.95).setStroke()
        path.lineWidth = 2
        path.stroke()
        image.unlockFocus()
        return image
    }

    private func makeScene() -> (SCNScene, SCNNode) {
        let scene = SCNScene()
        scene.background.contents = NSColor(calibratedRed: 0.012, green: 0.018, blue: 0.04, alpha: 1)

        let cameraNode = SCNNode()
        let camera = SCNCamera()
        camera.fieldOfView = 58
        camera.zNear = 0.05
        camera.zFar = 80
        camera.wantsHDR = true
        camera.bloomIntensity = 0.35
        camera.bloomBlurRadius = 12
        cameraNode.camera = camera
        scene.rootNode.addChildNode(cameraNode)

        // Central cube with six distinct faces: a clear orientation cue.
        let box = SCNBox(width: 0.95, height: 0.95, length: 0.95, chamferRadius: 0.06)
        let colors: [NSColor] = [.systemRed, .systemGreen, .systemBlue,
                                 .systemYellow, .systemOrange, .systemPurple]
        box.materials = colors.map { color in
            let material = SCNMaterial()
            material.diffuse.contents = color
            material.metalness.contents = 0.45
            material.roughness.contents = 0.3
            material.lightingModel = .physicallyBased
            return material
        }
        let cube = SCNNode(geometry: box)
        cube.position = SCNVector3(0, 0.15, 0)
        cube.eulerAngles = SCNVector3(0.28, 0.55, 0)
        scene.rootNode.addChildNode(cube)

        // Metallic ring around the cube.
        let ringGeometry = SCNTorus(ringRadius: 1.1, pipeRadius: 0.03)
        let ringMaterial = SCNMaterial()
        ringMaterial.diffuse.contents = NSColor(calibratedWhite: 0.95, alpha: 1)
        ringMaterial.metalness.contents = 0.95
        ringMaterial.roughness.contents = 0.15
        ringMaterial.lightingModel = .physicallyBased
        ringGeometry.materials = [ringMaterial]
        let ring = SCNNode(geometry: ringGeometry)
        ring.position = SCNVector3(0, 0.15, 0)
        ring.eulerAngles = SCNVector3(.pi / 2.2, 0.2, 0.1)
        scene.rootNode.addChildNode(ring)

        // Floating markers at different depths help depth perception.
        let markerPositions: [simd_float3] = [
            simd_float3(1.7, 0.9, -0.8), simd_float3(-1.6, 0.5, 0.9),
            simd_float3(1.5, -0.6, 1.0), simd_float3(-1.7, 1.3, -0.6),
        ]
        let markerColors: [NSColor] = [.systemTeal, .systemPink, .systemMint, .systemIndigo]
        for (index, position) in markerPositions.enumerated() {
            let sphere = SCNSphere(radius: 0.11)
            let material = SCNMaterial()
            material.diffuse.contents = markerColors[index]
            material.emission.contents = markerColors[index].withAlphaComponent(0.35)
            material.lightingModel = .physicallyBased
            sphere.materials = [material]
            let node = SCNNode(geometry: sphere)
            node.position = SCNVector3(position.x, position.y, position.z)
            scene.rootNode.addChildNode(node)
        }

        // Grid floor: strong parallax cue for camera translation.
        let floor = SCNFloor()
        floor.reflectivity = 0.12
        let floorMaterial = SCNMaterial()
        floorMaterial.diffuse.contents = gridTexture()
        floorMaterial.diffuse.wrapS = .repeat
        floorMaterial.diffuse.wrapT = .repeat
        floorMaterial.diffuse.contentsTransform = SCNMatrix4MakeScale(20, 20, 1)
        floorMaterial.lightingModel = .constant
        floor.materials = [floorMaterial]
        let floorNode = SCNNode(geometry: floor)
        floorNode.position = SCNVector3(0, -1.35, 0)
        scene.rootNode.addChildNode(floorNode)

        // Ring of pillars at a fixed radius: they sweep past as the head orbits.
        for index in 0..<14 {
            let angle = Float(index) / 14 * 2 * .pi
            let radius: Float = 5.6
            let height: Float = 0.7 + Float(index % 3) * 0.4
            let pillar = SCNBox(width: 0.09, height: CGFloat(height), length: 0.09, chamferRadius: 0.02)
            let material = SCNMaterial()
            material.diffuse.contents = NSColor.black
            material.emission.contents = NSColor(calibratedRed: 0.12, green: 0.5, blue: 0.85, alpha: 1)
            pillar.materials = [material]
            let node = SCNNode(geometry: pillar)
            node.position = SCNVector3(cos(angle) * radius, -1.35 + height / 2, sin(angle) * radius)
            scene.rootNode.addChildNode(node)
        }

        // Near-field particles sweep past the camera while orbiting.
        for index in 0..<20 {
            let angle = Float(index) / 20 * 2 * Float.pi
            let radius = Float(2.0) + Float(index % 5) * 0.22
            let height = Float(-0.5) + Float(index % 6) * 0.3
            let particle = SCNSphere(radius: 0.03)
            let material = SCNMaterial()
            material.diffuse.contents = NSColor.black
            material.emission.contents = NSColor(calibratedRed: 0.35, green: 0.9, blue: 1.0, alpha: 1)
            particle.materials = [material]
            let node = SCNNode(geometry: particle)
            node.position = SCNVector3(cos(angle) * radius, height, sin(angle) * radius)
            scene.rootNode.addChildNode(node)
        }

        // Floor ring marks the orbit circle.
        let orbitRing = SCNTorus(ringRadius: 2.55, pipeRadius: 0.012)
        let orbitMaterial = SCNMaterial()
        orbitMaterial.diffuse.contents = NSColor.black
        orbitMaterial.emission.contents = NSColor(calibratedRed: 0.1, green: 0.45, blue: 0.8, alpha: 1)
        orbitRing.materials = [orbitMaterial]
        let orbitNode = SCNNode(geometry: orbitRing)
        orbitNode.position = SCNVector3(0, -1.34, 0)
        orbitNode.eulerAngles = SCNVector3(Float.pi / 2, 0, 0)
        scene.rootNode.addChildNode(orbitNode)

        // Off-centre props give relative motion between near and far objects.
        let pyramid = SCNPyramid(width: 0.55, height: 0.95, length: 0.55)
        let pyramidMaterial = SCNMaterial()
        pyramidMaterial.diffuse.contents = NSColor.systemTeal
        pyramidMaterial.metalness.contents = 0.4
        pyramidMaterial.roughness.contents = 0.35
        pyramidMaterial.lightingModel = .physicallyBased
        pyramid.materials = [pyramidMaterial]
        let pyramidNode = SCNNode(geometry: pyramid)
        pyramidNode.position = SCNVector3(2.3, -0.9, 1.2)
        scene.rootNode.addChildNode(pyramidNode)

        let sideSphere = SCNSphere(radius: 0.42)
        let sideMaterial = SCNMaterial()
        sideMaterial.diffuse.contents = NSColor.systemOrange
        sideMaterial.metalness.contents = 0.5
        sideMaterial.roughness.contents = 0.3
        sideMaterial.lightingModel = .physicallyBased
        sideSphere.materials = [sideMaterial]
        let sideNode = SCNNode(geometry: sideSphere)
        sideNode.position = SCNVector3(-2.1, -0.9, -1.9)
        scene.rootNode.addChildNode(sideNode)

        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.color = NSColor(calibratedWhite: 0.5, alpha: 1)
        ambient.intensity = 500
        let ambientNode = SCNNode()
        ambientNode.light = ambient
        scene.rootNode.addChildNode(ambientNode)

        let key = SCNLight()
        key.type = .omni
        key.color = NSColor(calibratedRed: 0.8, green: 0.9, blue: 1.0, alpha: 1)
        key.intensity = 1800
        key.attenuationStartDistance = 1
        key.attenuationEndDistance = 12
        let keyNode = SCNNode()
        keyNode.light = key
        keyNode.position = SCNVector3(2.5, 3.0, 2.5)
        scene.rootNode.addChildNode(keyNode)

        let rim = SCNLight()
        rim.type = .omni
        rim.color = NSColor.systemPink
        rim.intensity = 900
        let rimNode = SCNNode()
        rimNode.light = rim
        rimNode.position = SCNVector3(-2.4, 1.2, -2.2)
        scene.rootNode.addChildNode(rimNode)

        return (scene, cameraNode)
    }
}
