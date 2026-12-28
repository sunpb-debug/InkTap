import Foundation
import Darwin

// Adapted from tohraan/pencilpad (MIT), PencilPad.m. Only the force
// centroid is used for geometry. Never read individual finger coordinates.
struct Centroid {
    var frame, padding: Int32
    var timestamp: Double
    var nx, ny, xmm, ymm, force: Float
}
struct Reading {
    var time: Double
    var x, y, force: Double
}
enum Input {
    case contacts(Int, Double)
    case force(Reading)
    case frame
}
private typealias Device = UnsafeMutableRawPointer
private typealias ContactCallback = @convention(c) (Device?, Device?, Int32, Double, Int32) -> Int32
private typealias ForceCallback = @convention(c) (Device?, UnsafeRawPointer?, Device?) -> Void
private typealias Make = @convention(c) () -> Device?
private typealias Contacts = @convention(c) (Device, ContactCallback) -> Void
private typealias Forces = @convention(c) (Device, ForceCallback) -> Void
private typealias FrameCallback = @convention(c) () -> Void
private typealias Frames = @convention(c) (Device, FrameCallback) -> Void
private typealias Start = @convention(c) (Device, Int32) -> Int32
private typealias Stop = @convention(c) (Device) -> Void

private func sendEvent(_ event: Input) {
    DispatchQueue.main.async { Sensor.handler?(event) }
}
private let contactCallback: ContactCallback = { _, _, count, _, _ in
    sendEvent(.contacts(Int(count), ProcessInfo.processInfo.systemUptime))
    return 0
}
private let forceCallback: ForceCallback = { _, raw, _ in
    guard let raw else { return }
    let c = raw.loadUnaligned(as: Centroid.self)
    sendEvent(.force(Reading(time: ProcessInfo.processInfo.systemUptime,
                             x: Double(c.nx), y: Double(c.ny), force: Double(c.force))))
}

final class Sensor {
    fileprivate static var handler: ((Input) -> Void)?
    private var device: Device?
    private var stopDevice: Stop?
    private var loaded = false
    private var startDevice: Start?
    private let library = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW)
    private func symbol<T>(_ name: String) throws -> T {
        guard let library, let pointer = dlsym(library, name) else {
            throw NSError(domain: "Solo", code: 1, userInfo: [NSLocalizedDescriptionKey: "系统缺少接口 " + name])
        }
        return unsafeBitCast(pointer, to: T.self)
    }
    func start(_ handler: @escaping (Input) -> Void) throws {
        if !loaded {
            let make: Make = try symbol("MTDeviceCreateDefault")
            let contacts: Contacts = try symbol("MTRegisterContactFrameCallback")
            let forces: Forces = try symbol("MTRegisterForceCentroidCallback")
            startDevice = try symbol("MTDeviceStart")
            stopDevice = try symbol("MTDeviceStop")
            guard let d = make() else {
                throw NSError(domain: "Solo", code: 2, userInfo: [NSLocalizedDescriptionKey: "未找到默认触控板"])
            }
            device = d
            if let frames: Frames = try? symbol("MTRegisterFullFrameCallback") {
                frames(d) { sendEvent(.frame) }
            }
            contacts(d, contactCallback)
            forces(d, forceCallback)
            loaded = true
        }
        guard let device, let startDevice, startDevice(device, 0) == 0 else {
            throw NSError(domain: "Solo", code: 3, userInfo: [NSLocalizedDescriptionKey: "无法启动触控板采样"])
        }
        Self.handler = handler
    }
    func stop() {
        Self.handler = nil
        if let device { stopDevice?(device) }
    }
}
