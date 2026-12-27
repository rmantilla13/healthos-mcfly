import Foundation
import simd

// The 3D body's mesh and camera (the web's src/body/scene.ts), apart from the drawing so they can be tested. The files
// are the web's own: public/body/man.glb and woman.glb, made by scripts/body-mesh.mjs.

/// A place on the body, and which way the skin there faces.
struct BodySpot {
    let at: SIMD3<Float>
    let facing: SIMD3<Float>
}

struct BodyMesh {
    /// The points' places, normals and skin values, and the triangles' corners, as the file packs them.
    let places: Data, normals: Data, skin: Data, corners: Data
    let cornerCount: Int
    let mid: SIMD3<Float>
    let half: Float
    let spots: [Spot: BodySpot]

    var tall: Float { mid.y + half }

    private struct File: Decodable {
        struct Node: Decodable {
            struct Extras: Decodable { let anchors: [String: Anchor] }
            struct Anchor: Decodable { let at: [Float]; let facing: [Float] }
            let translation: [Float]
            let scale: [Float]
            let extras: Extras
        }
        struct View: Decodable { let byteOffset: Int?; let byteLength: Int }
        struct Accessor: Decodable { let count: Int }
        let nodes: [Node]
        let bufferViews: [View]
        let accessors: [Accessor]
    }

    /// Reads a one-mesh .glb. Nil for a file that isn't one.
    init?(_ file: Data) {
        guard file.count > 28 else { return nil }
        let size = Int(file.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 12, as: UInt32.self).littleEndian })
        guard file.count >= 28 + size, let json = try? JSONDecoder().decode(File.self, from: file.subdata(in: 20..<20 + size)),
              let node = json.nodes.first, node.translation.count == 3, let half = node.scale.first,
              json.bufferViews.count >= 4, json.accessors.count >= 4 else { return nil }
        let bin = 28 + size
        let parts = json.bufferViews.prefix(4).compactMap { v -> Data? in
            let from = bin + (v.byteOffset ?? 0)
            return from + v.byteLength <= file.count ? file.subdata(in: from..<from + v.byteLength) : nil
        }
        guard parts.count == 4 else { return nil }
        (places, normals, skin, corners) = (parts[0], parts[1], parts[2], parts[3])
        cornerCount = json.accessors[3].count
        mid = SIMD3(node.translation)
        self.half = half
        var spots: [Spot: BodySpot] = [:]
        for (name, a) in node.extras.anchors where a.at.count == 3 && a.facing.count == 3 {
            if let spot = Spot(rawValue: name) { spots[spot] = BodySpot(at: SIMD3(a.at), facing: SIMD3(a.facing)) }
        }
        if let foot = spots[.foot] {
            let mirror = SIMD3<Float>(-1, 1, 1)
            spots[.otherFoot] = BodySpot(at: foot.at * mirror, facing: foot.facing * mirror)
        }
        self.spots = spots
    }

    @MainActor private static var read: [FigureVariant: BodyMesh] = [:]

    /// Each body is read once, however many pages show it.
    @MainActor static func of(_ variant: FigureVariant) async -> BodyMesh? {
        if let mesh = read[variant] { return mesh }
        guard let url = Bundle.main.url(forResource: variant.rawValue, withExtension: "glb") else { return nil }
        let mesh = await Task.detached(priority: .userInitiated) { (try? Data(contentsOf: url)).flatMap(BodyMesh.init) }.value
        read[variant] = mesh
        return mesh
    }
}

/// Where the eye is. `look`: the point of the body in the middle; `span`: how many metres of it fit top to bottom.
/// Angles in radians.
struct BodyCamera: Equatable {
    var yaw: Float
    var pitch: Float
    var look: SIMD3<Float>
    var span: Float

    /// A long lens, 22 degrees top to bottom, so the body never looks bulged.
    static let lens: Float = 1 / tan(11 * .pi / 180)

    /// How far away the eye is, so that `span` metres fill the height.
    var far: Float { span / 2 * Self.lens }

    var turn: simd_float3x3 {
        let (c, s, cp, sp) = (cos(yaw), sin(yaw), cos(pitch), sin(pitch))
        return simd_float3x3(columns: (SIMD3(c, sp * s, -cp * s), SIMD3(0, cp, sp), SIMD3(s, -sp * c, cp * c)))
    }

    /// Where a spot falls, as fractions from the top left of a picture this wide for its height, and how squarely it
    /// faces the viewer (below 0: turned away).
    func place(_ s: BodySpot, aspect: Float) -> (x: Float, y: Float, facing: Float) {
        let m = turn
        let p = m * (s.at - look)
        let away = far - p.z
        return (0.5 + p.x * Self.lens / aspect / away / 2, 0.5 - p.y * Self.lens / away / 2, (m * s.facing).z)
    }

    /// The whole body, or its upper or lower part turned so the spot faces you: close enough to see, never so close that
    /// it stops being a person.
    static func of(_ body: BodyMesh, spot: BodySpot?, aspect: Float) -> BodyCamera {
        let tall = body.tall
        let whole = BodyCamera(yaw: 0, pitch: 0.04, look: SIMD3(0, tall * 0.5, 0), span: max(tall * 1.1, tall * 0.56 / aspect))
        guard let spot else { return whole }
        let span = max(tall * 0.7, 0.7 / aspect)
        let y = span > tall ? whole.look.y : spot.at.y > tall * 0.44 ? tall * 1.05 - span / 2 : span / 2 - tall * 0.07
        return BodyCamera(yaw: atan2(-spot.facing.x, spot.facing.z) * 0.8, pitch: 0.06, look: SIMD3(spot.at.x * 0.5, y, spot.at.z * 0.5), span: span)
    }

    /// Part of the way to another.
    func toward(_ to: BodyCamera, _ t: Float) -> BodyCamera {
        BodyCamera(yaw: yaw + (to.yaw - yaw) * t, pitch: pitch + (to.pitch - pitch) * t, look: look + (to.look - look) * t, span: span + (to.span - span) * t)
    }

    func apart(from other: BodyCamera) -> Float { abs(other.yaw - yaw) + abs(other.span - span) + simd_length(other.look - look) }
}

/// How the body moves: its heart, its breath, and what moves together.
enum BodyRhythm {
    /// One heartbeat, from 0 to 1 and back: a strong beat and the softer one after it.
    static func beat(_ t: Double) -> Double { exp(-pow((t - 0.06) / 0.06, 2)) + 0.45 * exp(-pow((t - 0.3) / 0.07, 2)) }

    /// One breath: in over two fifths of it, out over the rest.
    static func breath(_ t: Double) -> Double {
        t < 0.4 ? 0.5 - 0.5 * cos(t / 0.4 * .pi) : 0.5 + 0.5 * cos((t - 0.4) / 0.6 * .pi)
    }

    /// Both lungs for a breath, one foot and then the other for a step.
    static func together(_ spot: Spot) -> [Spot] {
        switch spot {
        case .lungLeft: [.lungLeft, .lungRight]
        case .foot: [.foot, .otherFoot]
        default: [spot]
        }
    }
}
