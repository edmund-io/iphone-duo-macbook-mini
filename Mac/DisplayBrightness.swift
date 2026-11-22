import CoreGraphics
import Darwin

/// DisplayServices is optional. A Mac without these symbols can still use the
/// receiver's ordinary system brightness-key events.
struct DisplayBrightness {
    let read: (CGDirectDisplayID) -> Float?
    let write: (CGDirectDisplayID, Float) -> Bool

    func step(up: Bool, on display: CGDirectDisplayID) -> Bool {
        guard let current = read(display), current.isFinite, (0...1).contains(current) else { return false }
        let next = min(1, max(0, current + (up ? 1 : -1) / 16))
        return next == current || write(display, next)
    }

    static let system: Self? = {
        typealias CanChange = @convention(c) (CGDirectDisplayID) -> Bool
        typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
        typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        guard let library = dlopen(path, RTLD_LOCAL | RTLD_LAZY) else { return nil }
        guard let canSymbol = dlsym(library, "DisplayServicesCanChangeBrightness"),
              let getSymbol = dlsym(library, "DisplayServicesGetBrightness"),
              let setSymbol = dlsym(library, "DisplayServicesSetBrightness") else {
            dlclose(library)
            return nil
        }
        // This singleton retains the loaded image for the lifetime of its function pointers.
        let canChange = unsafeBitCast(canSymbol, to: CanChange.self)
        let get = unsafeBitCast(getSymbol, to: Get.self)
        let set = unsafeBitCast(setSymbol, to: Set.self)
        return Self(read: { id in
            guard CGDisplayIsBuiltin(id) != 0, canChange(id) else { return nil }
            var value: Float = 0
            return get(id, &value) == 0 ? value : nil
        }, write: { id, value in set(id, value) == 0 })
    }()
}
