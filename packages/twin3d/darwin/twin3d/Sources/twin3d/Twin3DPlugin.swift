// GPU renderer for Printer Hub's live 3D printer view (SceneKit on Metal).
//
// Dart sends the printer model once (moving groups with per-triangle colours,
// per-corner normals and material codes) and then a frame per view change
// (camera, group positions, door angle, colours). Each frame is drawn on the
// GPU with a real depth buffer into an IOSurface-backed pixel buffer that
// Flutter shows as a Texture. Same code on iPhone and Mac.

import CoreVideo
import Foundation
import Metal
import QuartzCore
import SceneKit

#if os(iOS)
  import Flutter
#elseif os(macOS)
  import FlutterMacOS
#endif

// Material codes in a triangle colour's alpha byte (as lib/twin_raster.dart).
private let shellA: UInt32 = 0xFE
private let glassA: UInt32 = 0x40
private let insideA: UInt32 = 0xFD
private let decalA: UInt32 = 0xFC
private let darkGlassA: UInt32 = 0x9E

public class Twin3DPlugin: NSObject, FlutterPlugin {
  private let textures: FlutterTextureRegistry
  private var views: [Int64: Twin3DView] = [:]

  init(textures: FlutterTextureRegistry) {
    self.textures = textures
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    #if os(iOS)
      let messenger = registrar.messenger()
      let tex = registrar.textures()
    #else
      let messenger = registrar.messenger
      let tex = registrar.textures
    #endif
    let channel = FlutterMethodChannel(name: "printerhub/twin3d", binaryMessenger: messenger)
    registrar.addMethodCallDelegate(Twin3DPlugin(textures: tex), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let a = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "create":
      guard let view = Twin3DView.make() else {
        result(nil)  // no Metal: Dart keeps its own renderer
        return
      }
      let id = textures.register(view)
      view.onFrame = { [weak self] in self?.textures.textureFrameAvailable(id) }
      views[id] = view
      result(id)
    case "setModel":
      views[viewId(a)]?.setModel(a)
      result(nil)
    case "setLines":
      views[viewId(a)]?.setLines(a)
      result(nil)
    case "setPath":
      views[viewId(a)]?.setPath(a)
      result(nil)
    case "setPathCount":
      views[viewId(a)]?.setPathCount(a)
      result(nil)
    case "frame":
      views[viewId(a)]?.frame(a)
      result(nil)
    case "dispose":
      let i = viewId(a)
      textures.unregisterTexture(i)
      views.removeValue(forKey: i)
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func viewId(_ a: [String: Any]) -> Int64 { (a["id"] as? NSNumber)?.int64Value ?? -1 }
}

private func floats(_ v: Any?) -> [Float] {
  guard let d = v as? FlutterStandardTypedData else { return [] }
  return d.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
}

private func bytes(_ v: Any?) -> Data? { (v as? FlutterStandardTypedData)?.data }

private func doubles(_ v: Any?) -> [Double] { (v as? [NSNumber])?.map { $0.doubleValue } ?? [] }

private func colour(_ argb: UInt32, alpha: CGFloat = 1) -> Any {
  let r = CGFloat((argb >> 16) & 0xFF) / 255, g = CGFloat((argb >> 8) & 0xFF) / 255, b = CGFloat(argb & 0xFF) / 255
  #if os(iOS)
    return UIColor(red: r, green: g, blue: b, alpha: alpha)
  #else
    return NSColor(srgbRed: r, green: g, blue: b, alpha: alpha)
  #endif
}

/// One printer view: a scene with the model's moving groups, rendered into a
/// pixel buffer that Flutter shows.
final class Twin3DView: NSObject, FlutterTexture {
  var onFrame: (() -> Void)?

  private let device: MTLDevice
  private let queue: MTLCommandQueue
  private let renderer: SCNRenderer
  private let scene = SCNScene()
  private let camera = SCNNode()
  private var groups: [SCNNode] = []  // frame, bed, gantry, head, door (the door turns on its hinge)
  private var ownMaterials: [[SCNMaterial]] = []  // per group: the parts coloured by the group's colour
  private var shells: [SCNMaterial] = []
  private var insides: [SCNNode] = []
  private let lines = SCNNode()
  // The whole toolpath as flat filament strands, uploaded once per file; setPathCount
  // shows the first N (how far the print is) without rebuilding anything.
  private let path = SCNNode()
  private var pathElement: SCNGeometryElement?
  private var pathSegs = 0

  private var pixelBuffer: CVPixelBuffer?
  private var textureCache: CVMetalTextureCache?
  private var target: MTLTexture?
  private var depth: MTLTexture?
  private var size = (0, 0)
  private let lock = NSLock()

  /// A view, or nil without Metal.
  static func make() -> Twin3DView? {
    guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { return nil }
    return Twin3DView(device: d, queue: q)
  }

  private init(device d: MTLDevice, queue q: MTLCommandQueue) {
    device = d
    queue = q
    renderer = SCNRenderer(device: d, options: nil)
    super.init()
    CVMetalTextureCacheCreate(nil, nil, d, nil, &textureCache)
    scene.background.contents = colour(0, alpha: 0)
    renderer.scene = scene
    renderer.autoenablesDefaultLighting = false

    let cam = SCNCamera()
    cam.projectionDirection = .vertical
    cam.zNear = 10
    cam.zFar = 20000
    camera.camera = cam
    scene.rootNode.addChildNode(camera)
    renderer.pointOfView = camera

    // Lighting as the approved renders: a key light over your shoulder, a softer
    // fill from the other side, and soft ambient light; both move with the camera.
    let key = SCNNode()
    key.light = SCNLight()
    key.light!.type = .directional
    key.light!.intensity = 620
    key.eulerAngles = SCNVector3(-0.55, -0.3, 0)
    camera.addChildNode(key)
    let fill = SCNNode()
    fill.light = SCNLight()
    fill.light!.type = .directional
    fill.light!.intensity = 200
    fill.eulerAngles = SCNVector3(-0.2, 0.9, 0)
    camera.addChildNode(fill)
    let ambient = SCNNode()
    ambient.light = SCNLight()
    ambient.light!.type = .ambient
    ambient.light!.intensity = 330
    scene.rootNode.addChildNode(ambient)
    scene.rootNode.addChildNode(lines)
    scene.rootNode.addChildNode(path)
  }

  // MARK: model

  func setModel(_ a: [String: Any]) {
    groups.forEach { $0.removeFromParentNode() }
    groups = []
    ownMaterials = []
    shells = []
    insides = []
    let list = a["groups"] as? [[String: Any]] ?? []
    let hinge = doubles(a["hinge"])
    for (gi, g) in list.enumerated() {
      let node = SCNNode()
      scene.rootNode.addChildNode(node)
      var holder = node
      if gi == 4, hinge.count == 2 {
        // The door turns about a vertical line through its hinge.
        node.position = SCNVector3(hinge[0], hinge[1], 0)
        let turn = SCNNode()
        turn.position = SCNVector3(-hinge[0], -hinge[1], 0)
        node.addChildNode(turn)
        holder = turn
      }
      groups.append(node)
      ownMaterials.append(build(g, into: holder))
    }
  }

  /// Builds one group's geometry, one SCNGeometry per kind of material; returns the
  /// materials that take the group's own colour (heat glow, accent).
  private func build(_ g: [String: Any], into node: SCNNode) -> [SCNMaterial] {
    let v = floats(g["v"])
    let nrm = bytes(g["n"])
    let tint = bytes(g["c"])
    let tris = v.count / 9
    // kind: 0 coloured, 1 group colour, 2 glass, 3 dark glass, 4 cover (shell), 5 inside, 6 decal
    var pos = [[Float]](repeating: [], count: 7), nor = pos, col = pos
    for k in 0..<7 {
      pos[k].reserveCapacity(tris * 9)
      nor[k].reserveCapacity(tris * 9)
      col[k].reserveCapacity(tris * 12)
    }
    var n = [Float](repeating: 0, count: 9)
    for t in 0..<tris {
      var c: UInt32 = 0
      if let tint = tint, tint.count >= (t + 1) * 4 {
        c = tint.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: t * 4, as: UInt32.self) }
      }
      let mat = c >> 24
      let kind: Int
      if c == 0 {
        kind = 1
      } else if mat == glassA {
        kind = 2
      } else if mat == darkGlassA {
        kind = 3
      } else if mat == shellA {
        kind = 4
      } else if mat == insideA {
        kind = 5
      } else if mat == decalA {
        kind = 6
      } else {
        kind = 0
      }
      let i = t * 9
      // Corner normals (int8 / 127), or the face normal.
      if let nrm = nrm, nrm.count >= i + 9 {
        nrm.withUnsafeBytes { p in
          for k in 0..<9 { n[k] = Float(p.load(fromByteOffset: i + k, as: Int8.self)) / 127 }
        }
      } else {
        let ax = v[i + 3] - v[i], ay = v[i + 4] - v[i + 1], az = v[i + 5] - v[i + 2]
        let bx = v[i + 6] - v[i], by = v[i + 7] - v[i + 1], bz = v[i + 8] - v[i + 2]
        var nx = ay * bz - az * by, ny = az * bx - ax * bz, nz = ax * by - ay * bx
        let l = max(1e-9, (nx * nx + ny * ny + nz * nz).squareRoot())
        nx /= l
        ny /= l
        nz /= l
        for k in 0..<3 {
          n[k * 3] = nx
          n[k * 3 + 1] = ny
          n[k * 3 + 2] = nz
        }
      }
      let r = Float((c >> 16) & 0xFF) / 255, gg = Float((c >> 8) & 0xFF) / 255, b = Float(c & 0xFF) / 255
      let lift: Float = kind == 6 ? 0.25 : 0  // decals lie flush on a cover: lift them a hair
      for k in 0..<3 {
        for j in 0..<3 {
          pos[kind].append(v[i + k * 3 + j] + n[k * 3 + j] * lift)
          nor[kind].append(n[k * 3 + j])
        }
        if kind == 1 {
          col[kind] += [1, 1, 1, 1]
        } else {
          col[kind] += [r, gg, b, 1]
        }
      }
    }
    var own: [SCNMaterial] = []
    for kind in 0..<7 where !pos[kind].isEmpty {
      let count = pos[kind].count / 3
      let idx = Array(0..<UInt32(count))
      let geo = SCNGeometry(
        sources: [source(pos[kind], .vertex, 3), source(nor[kind], .normal, 3), source(col[kind], .color, 4)],
        elements: [
          SCNGeometryElement(
            data: idx.withUnsafeBufferPointer { Data(buffer: $0) }, primitiveType: .triangles,
            primitiveCount: count / 3, bytesPerIndex: 4)
        ])
      let m = SCNMaterial()
      m.lightingModel = .blinn
      m.diffuse.contents = colour(0xFFFFFF)
      m.specular.contents = colour(0x333333)
      m.shininess = 0.35
      let child = SCNNode(geometry: geo)
      switch kind {
      case 1: own.append(m)
      case 2, 3:
        m.transparency = kind == 2 ? 0.22 : 0.62
        m.writesToDepthBuffer = false
        m.isDoubleSided = true
        child.renderingOrder = 10  // glass after the solid parts
      case 4: shells.append(m)
      case 5: insides.append(child)
      default: break
      }
      geo.materials = [m]
      node.addChildNode(child)
    }
    return own
  }

  private func source(_ f: [Float], _ s: SCNGeometrySource.Semantic, _ comps: Int) -> SCNGeometrySource {
    let data = f.withUnsafeBufferPointer { Data(buffer: $0) }
    return SCNGeometrySource(
      data: data, semantic: s, vectorCount: f.count / comps, usesFloatComponents: true,
      componentsPerVector: comps, bytesPerComponent: 4, dataOffset: 0, dataStride: comps * 4)
  }

  /// The printed part and the next moves: line segments (x, y, z pairs, on the bed)
  /// with an RGBA colour each, depth-tested like everything else.
  /// a["v"]: x1, y1, z, x2, y2 per segment (bed centred, z = the layer's top); a["c"]: RGBA per
  /// segment; a["w"], a["h"]: strand width and layer height (mm). Each segment is a flat strip on
  /// top plus an upright one along its middle, so the part reads as solid from any side.
  func setPath(_ a: [String: Any]) {
    path.childNodes.forEach { $0.removeFromParentNode() }
    pathElement = nil
    pathSegs = 0
    let v = floats(a["v"])
    guard let c = bytes(a["c"]), v.count >= 5 else { return }
    let w = Float((a["w"] as? NSNumber)?.doubleValue ?? 0.45) / 2
    let h = Float((a["h"] as? NSNumber)?.doubleValue ?? 0.2)
    let segs = min(v.count / 5, c.count / 4)
    // Colours as bytes: a quarter of float colours, so a 1M-move job still fits.
    var pos = [Float](), nor = [Float](), col = [UInt8](), idx = [UInt32]()
    pos.reserveCapacity(segs * 24); nor.reserveCapacity(segs * 24); col.reserveCapacity(segs * 32); idx.reserveCapacity(segs * 12)
    c.withUnsafeBytes { p in
      for s in 0..<segs {
        let x1 = v[s * 5], y1 = v[s * 5 + 1], z = v[s * 5 + 2], x2 = v[s * 5 + 3], y2 = v[s * 5 + 4]
        var dx = x2 - x1, dy = y2 - y1
        let len = max((dx * dx + dy * dy).squareRoot(), 1e-6)
        dx /= len; dy /= len
        let nx = -dy * w, ny = dx * w  // across the strand
        let base = UInt32(pos.count / 3)
        // top strip
        pos += [x1 + nx, y1 + ny, z, x1 - nx, y1 - ny, z, x2 - nx, y2 - ny, z, x2 + nx, y2 + ny, z]
        nor += [0, 0, 1, 0, 0, 1, 0, 0, 1, 0, 0, 1]
        // upright strip
        pos += [x1, y1, z, x1, y1, z - h, x2, y2, z - h, x2, y2, z]
        let sx = -dy, sy = dx
        nor += [sx, sy, 0.3, sx, sy, 0.3, sx, sy, 0.3, sx, sy, 0.3]
        let rgba = (0..<4).map { p.load(fromByteOffset: s * 4 + $0, as: UInt8.self) }
        for _ in 0..<8 { col += rgba }
        idx += [base, base + 1, base + 2, base, base + 2, base + 3,
                base + 4, base + 5, base + 6, base + 4, base + 6, base + 7]
      }
    }
    let element = SCNGeometryElement(
      data: idx.withUnsafeBufferPointer { Data(buffer: $0) }, primitiveType: .triangles,
      primitiveCount: segs * 4, bytesPerIndex: 4)
    let colors = SCNGeometrySource(
      data: Data(col), semantic: .color, vectorCount: col.count / 4, usesFloatComponents: false,
      componentsPerVector: 4, bytesPerComponent: 1, dataOffset: 0, dataStride: 4)
    let geo = SCNGeometry(sources: [source(pos, .vertex, 3), source(nor, .normal, 3), colors],
                          elements: [element])
    let m = SCNMaterial()
    m.lightingModel = .lambert
    m.isDoubleSided = true
    m.diffuse.contents = colour(0xFFFFFF)
    geo.materials = [m]
    path.addChildNode(SCNNode(geometry: geo))
    pathElement = element
    pathSegs = segs
    showPath(0)
  }

  func setPathCount(_ a: [String: Any]) {
    showPath((a["n"] as? NSNumber)?.intValue ?? 0)
    redraw()
  }

  /// The part changed but the camera didn't: draw again, or it shows only at the next camera move.
  private func redraw() {
    guard pixelBuffer != nil else { return }
    SCNTransaction.flush()  // apply the change now, not at the end of this run loop turn
    render(size.0, size.1)
  }

  private func showPath(_ n: Int) {
    let shown = max(0, min(n, pathSegs))
    path.isHidden = shown == 0
    if #available(iOS 14.0, macOS 11.0, *) {
      pathElement?.primitiveRange = NSRange(location: 0, length: shown * 4)
    }
  }

  func setLines(_ a: [String: Any]) {
    lines.childNodes.forEach { $0.removeFromParentNode() }
    let v = floats(a["v"])
    guard let c = bytes(a["c"]), v.count >= 6 else { return redraw() }
    let segs = min(v.count / 6, c.count / 4)
    var cols = [Float]()
    cols.reserveCapacity(segs * 8)
    c.withUnsafeBytes { p in
      for s in 0..<segs {
        let rgba = (0..<4).map { Float(p.load(fromByteOffset: s * 4 + $0, as: UInt8.self)) / 255 }
        cols += rgba
        cols += rgba
      }
    }
    let count = segs * 2
    let idx = Array(0..<UInt32(count))
    let geo = SCNGeometry(
      sources: [source(Array(v[0..<(segs * 6)]), .vertex, 3), source(cols, .color, 4)],
      elements: [
        SCNGeometryElement(
          data: idx.withUnsafeBufferPointer { Data(buffer: $0) }, primitiveType: .line,
          primitiveCount: segs, bytesPerIndex: 4)
      ])
    let m = SCNMaterial()
    m.lightingModel = .constant
    m.diffuse.contents = colour(0xFFFFFF)
    geo.materials = [m]
    lines.addChildNode(SCNNode(geometry: geo))
    redraw()
  }

  // MARK: frame

  func frame(_ a: [String: Any]) {
    let w = (a["w"] as? NSNumber)?.intValue ?? 0, h = (a["h"] as? NSNumber)?.intValue ?? 0
    guard w > 0, h > 0, w <= 8192, h <= 8192 else { return }
    let eye = doubles(a["eye"]), look = doubles(a["target"])
    let offsets = doubles(a["offsets"])
    let cols = (a["colors"] as? [NSNumber])?.map { $0.uint32Value } ?? []
    let cutaway = a["cutaway"] as? Bool ?? false

    SCNTransaction.begin()
    SCNTransaction.disableActions = true
    camera.camera!.fieldOfView = CGFloat((a["fov"] as? NSNumber)?.doubleValue ?? 30)
    if eye.count == 3, look.count == 3 {
      camera.position = SCNVector3(eye[0], eye[1], eye[2])
      camera.look(
        at: SCNVector3(look[0], look[1], look[2]), up: SCNVector3(0, 0, 1), localFront: SCNVector3(0, 0, -1))
    }
    for (i, node) in groups.enumerated() {
      if i == 4 {
        node.eulerAngles = SCNVector3(0, 0, (a["door"] as? NSNumber)?.doubleValue ?? 0)
      } else if offsets.count >= i * 3 + 3 {
        node.position = SCNVector3(offsets[i * 3], offsets[i * 3 + 1], offsets[i * 3 + 2])
      }
      if i < cols.count, i < ownMaterials.count {
        for m in ownMaterials[i] { m.diffuse.contents = colour(cols[i]) }
      }
    }
    if offsets.count >= 6 {  // the part sits on the bed
      lines.position = SCNVector3(0, 0, offsets[5])
      path.position = lines.position
    }
    for m in shells {
      m.transparency = cutaway ? 0.06 : 1
      m.writesToDepthBuffer = !cutaway
    }
    for n in insides { n.isHidden = !cutaway }
    SCNTransaction.commit()

    render(w, h)
  }

  private func render(_ w: Int, _ h: Int) {
    if size != (w, h) || pixelBuffer == nil { makeTargets(w, h) }
    guard let target = target, let depth = depth, let cmd = queue.makeCommandBuffer() else { return }
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = target
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
    pass.colorAttachments[0].storeAction = .store
    pass.depthAttachment.texture = depth
    pass.depthAttachment.loadAction = .clear
    pass.depthAttachment.clearDepth = 1
    pass.depthAttachment.storeAction = .dontCare
    renderer.render(
      atTime: CACurrentMediaTime(), viewport: CGRect(x: 0, y: 0, width: w, height: h), commandBuffer: cmd,
      passDescriptor: pass)
    cmd.addCompletedHandler { [weak self] _ in
      DispatchQueue.main.async { self?.onFrame?() }
    }
    cmd.commit()
  }

  private func makeTargets(_ w: Int, _ h: Int) {
    let attrs: [CFString: Any] = [
      kCVPixelBufferMetalCompatibilityKey: true,
      kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
    ]
    var pb: CVPixelBuffer?
    CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &pb)
    guard let pb = pb, let cache = textureCache else { return }
    var tex: CVMetalTexture?
    CVMetalTextureCacheCreateTextureFromImage(nil, cache, pb, nil, .bgra8Unorm, w, h, 0, &tex)
    guard let tex = tex else { return }
    let dd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: w, height: h, mipmapped: false)
    dd.usage = .renderTarget
    dd.storageMode = .private
    lock.lock()
    size = (w, h)
    pixelBuffer = pb
    target = CVMetalTextureGetTexture(tex)
    depth = device.makeTexture(descriptor: dd)
    lock.unlock()
  }

  func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    lock.lock()
    defer { lock.unlock() }
    guard let pb = pixelBuffer else { return nil }
    return Unmanaged.passRetained(pb)
  }
}
