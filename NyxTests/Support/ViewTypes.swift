import Foundation
import MachO
import SwiftUI

/// Every view and view modifier compiled into Nyx, private ones too, found from the type records the compiler leaves in
/// its binaries, and how deep each one's type nests. The iPhone's and the watch's `ViewTypeDepthTests` share it.
///
/// A view's whole layout is one Swift type, and the runtime builds that type by recursion on the main thread the first
/// time the view is drawn. An iPhone and an Apple Watch give that thread 1 MB and a simulator 8, so a type nested too
/// deeply crashes only on a real device, as Plan's month and the watch's rectangular complication did in 2.17 (42).
/// Depth is a warning, not the whole cost: a wide type takes more stack at each level, so each device has its own limit.
enum ViewTypes {
    /// Each view's name and depth, deepest first. A part kept apart by `ownType` counts only where it is a view of its own.
    static func depths() -> [(name: String, depth: Int)] {
        nonisolated(unsafe) var rows: [(name: String, depth: Int)] = []
        let done = DispatchSemaphore(value: 0)
        // On a thread with room to spare, so a type nested too deeply is named by the test rather than crashing it.
        let thread = Thread {
            rows = all().compactMap { type in body(type).map { (_typeName(type, qualified: true), depth($0)) } }
            done.signal()
        }
        thread.stackSize = 64 << 20
        thread.start()
        done.wait()
        return rows.sorted { $0.depth > $1.depth }
    }

    /// Every struct in Nyx's own binaries that is a view or a view modifier.
    private static func all() -> [Any.Type] {
        var found: [Any.Type] = []
        for image in 0..<_dyld_image_count() {
            guard let path = _dyld_get_image_name(image).map({ String(cString: $0) }), path.contains("/Nyx"),
                  let raw = _dyld_get_image_header(image) else { continue }
            let header = UnsafeRawPointer(raw).assumingMemoryBound(to: mach_header_64.self)
            var size: UInt = 0
            guard let start = getsectiondata(header, "__TEXT", "__swift5_types", &size) else { continue }
            for offset in stride(from: 0, to: Int(size), by: 4) {
                let record = UnsafeRawPointer(start) + offset, relative = Int(record.load(as: Int32.self))
                // The low bits say how the record points at its type; 0 is directly.
                guard relative & 3 == 0 else { continue }
                let descriptor = record + relative, flags = descriptor.load(as: UInt32.self)
                // 17 is a struct; 0x80 marks a generic one, which has no single type to measure.
                guard flags & 0x1F == 17, flags & 0x80 == 0 else { continue }
                let field = descriptor + 12, access = Int(field.load(as: Int32.self))
                guard access != 0 else { continue }
                typealias Accessor = @convention(c) (Int) -> UnsafeRawPointer
                let type = unsafeBitCast(unsafeBitCast(field + access, to: Accessor.self)(0), to: Any.Type.self)
                if type is any View.Type || type is any ViewModifier.Type { found.append(type) }
            }
        }
        return found
    }

    /// The type of what a view or a modifier draws.
    private static func body(_ type: Any.Type) -> Any.Type? {
        func view<V: View>(_: V.Type) -> Any.Type { V.Body.self }
        func modifier<M: ViewModifier>(_: M.Type) -> Any.Type { M.Body.self }
        if let type = type as? any View.Type { return view(type) }
        if let type = type as? any ViewModifier.Type { return modifier(type) }
        return nil
    }

    /// How many types deep the innermost one lies.
    private static func depth(_ type: Any.Type) -> Int {
        var now = 0, most = 0
        for byte in _typeName(type, qualified: false).utf8 {
            switch byte {
            case UInt8(ascii: "<"), UInt8(ascii: "("): now += 1; most = max(most, now)
            case UInt8(ascii: ">"), UInt8(ascii: ")"): now -= 1
            default: break
            }
        }
        return most
    }
}
