import AppKit
import MixerCore
import MixerEngine
import SkinKit

/// Connects one instance of the drawn interface to the model: describes the mixer to SkinKit,
/// renders it, and carries out whatever the user did to it.
@MainActor
final class SkinController {
    let model: MixerModel
    /// The small version shown from the menu bar.
    let compact: Bool

    private let memory: UnsafeMutableRawPointer
    private let skin: OpaquePointer
    private let started = ProcessInfo.processInfo.systemUptime

    /// The apps in the order they were last described; action indices point into this.
    private var apps: [MixerApp] = []
    private var others: [MixerApp] = []
    private var uids: [String: Int] = [:]
    private var iconSlots: [Int: String] = [:]
    private var iconCache: [String: [UInt8]] = [:]
    private var curve: (rack: EffectRack, points: [Float])?
    private var pixels: [UInt8] = []
    private var drawn: [UInt8] = []

    init(model: MixerModel, compact: Bool) {
        self.model = model
        self.compact = compact
        memory = .allocate(byteCount: Int(sk_size()), alignment: 8)
        skin = sk_init(memory)
    }

    deinit {
        memory.deallocate()
    }

    /// Size in skin pixels, before scaling up.
    var size: CGSize { CGSize(width: Int(sk_width(skin)), height: Int(sk_height(skin))) }
    var menuOpen: Bool { sk_menu_open(skin) }

    func showOptions() { sk_show_options(skin, true) }

    // MARK: - Drawing

    /// Returns a new picture, or nil if nothing has changed since the last one.
    func render() -> CGImage? {
        describe()
        let width = Int(sk_width(skin)), height = Int(sk_height(skin))
        let count = width * height * 4
        guard count > 0 else { return nil }
        if pixels.count != count { pixels = [UInt8](repeating: 0, count: count) }
        pixels.withUnsafeMutableBufferPointer { sk_render(skin, $0.baseAddress) }
        guard pixels != drawn else { return nil }
        drawn = pixels
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    private func set<K: BinaryInteger>(_ key: K, _ value: Double) {
        sk_set(skin, Int32(key), value)
    }

    private func set<K: BinaryInteger>(_ key: K, _ flag: Bool) {
        sk_set(skin, Int32(key), flag ? 1 : 0)
    }

    private func text<K: BinaryInteger>(_ kind: K, _ index: Int, _ value: String) {
        sk_set_text(skin, Int32(kind), Int32(index), Self.plain(value))
    }

    /// The bitmap font is ASCII, so names are transliterated.
    private static func plain(_ text: String) -> String {
        let latin = text.applyingTransform(.toLatin, reverse: false)?
            .applyingTransform(.stripDiacritics, reverse: false) ?? text
        return String(latin.unicodeScalars.map { (32..<127).contains($0.value) ? Character($0) : "?" })
    }

    private func uid(_ id: String) -> Int {
        if let known = uids[id] { return known }
        let next = uids.count + 1
        uids[id] = next
        return next
    }

    private func describe() {
        let snapshot = model.snapshot
        let visual = model.visual

        // An open effects rack stays on screen after its app goes quiet.
        let openIndex = Int(sk_open_app(skin))
        let openID = apps.indices.contains(openIndex) ? apps[openIndex].id : nil
        var list = Array(snapshot.apps.prefix(Int(SK_MAX_APPS)))
        if let openID, !list.contains(where: { $0.id == openID }), let gone = model.lastSeen(openID),
           list.count < Int(SK_MAX_APPS) {
            list.append(gone)
        }
        apps = list
        others = Array(snapshot.otherApps.prefix(14))

        set(SK_TIME, ProcessInfo.processInfo.systemUptime - started)
        set(SK_ANIM, visual.motionAmount)
        set(SK_MASTER, snapshot.masterVolume ?? 0)
        set(SK_MASTER_MUTE, snapshot.masterMuted ?? false)
        set(SK_HAS_VOLUME, snapshot.masterVolume != nil)
        set(SK_HAS_MUTE, snapshot.masterMuted != nil)
        set(SK_APP_COUNT, Double(apps.count))
        set(SK_OTHER_COUNT, Double(others.count))
        let devices = Array(snapshot.outputDevices.prefix(16))
        let current = devices.firstIndex { $0.id == snapshot.defaultOutputID }
        set(SK_DEVICE_COUNT, Double(devices.count))
        set(SK_DEVICE, Double(current ?? 0))
        set(SK_HAS_OUTPUT, current != nil)
        for (index, device) in devices.enumerated() { text(SK_T_DEVICE, index, device.name) }

        let capture: Int
        switch snapshot.captureStatus {
        case .idle: capture = 0
        case .verifying: capture = 1
        case .active: capture = 2
        case .blocked: capture = 3
        }
        set(SK_CAPTURE, Double(capture))
        let mode: Int
        switch model.motion.mode {
        case .bounce: mode = 0
        case .float: mode = 1
        case .still: mode = 2
        }
        set(SK_MOVE_MODE, Double(mode))
        set(SK_COMPACT, compact)
        let background: Int
        switch visual.background {
        case .sky: background = 0
        case .custom: background = 1
        case .desktop: background = 2
        }
        set(SK_BACKGROUND, Double(background))
        set(SK_HAS_PICTURE, model.backdrop.custom != nil)
        set(SK_BG_FIT, visual.backgroundFit == .fit)
        set(SK_BG_X, visual.backgroundX)
        set(SK_BG_Y, visual.backgroundY)
        set(SK_BG_DIM, visual.backgroundDim)
        set(SK_BOUNCE_ON_OPEN, visual.bounceOnLaunch)
        set(SK_FLOATY, visual.floatingPhysics)
        set(SK_HOLD, visual.holdWhileHovered)
        set(SK_MOVE_INTENSITY, visual.movementIntensity)
        set(SK_ANIM_INTENSITY, visual.animationIntensity)
        set(SK_REDUCE_MOTION, visual.reduceMotion)
        set(SK_FIREWORKS, visual.fireworks)
        set(SK_SPARKS, visual.clickSparks)
        set(SK_VISUALISERS, visual.visualisers)
        set(SK_LISTEN_ALL, visual.listenToAll)
        set(SK_SIZE, Double(visual.playerSize))
        set(SK_REMEMBER_VOLUMES, model.rememberVolumes)
        set(SK_REMEMBER_EFFECTS, model.rememberEffects)
        set(SK_AUTO_ADD, model.autoDetect)
        set(SK_LOGIN, model.launchAtLogin)
        set(SK_START_MINIMISED, model.startMinimised)
        set(SK_TESTING, model.isTesting)
        set(SK_LOADING, snapshot.isLoading)

        for (index, preset) in EQSettings.presets.enumerated() { text(SK_T_EQ_PRESET, index, preset.name) }
        set(SK_EQ_PRESETS, Double(EQSettings.presets.count))
        for (index, preset) in EffectRack.factoryPresets.enumerated() { text(SK_T_FACTORY_PRESET, index, preset.name) }
        set(SK_FACTORY_PRESETS, Double(EffectRack.factoryPresets.count))

        text(SK_T_ERROR, 0, snapshot.errorMessage ?? "")
        text(SK_T_MESSAGE, 0, model.testMessage ?? model.loginItemMessage ?? model.backdrop.message ?? "")
        for (index, app) in others.enumerated() { text(SK_T_OTHER, index, app.name) }

        for (index, app) in apps.enumerated() { describe(app, at: index) }

        // The effects windows show the open app's presets and equaliser curve.
        let open = Int(sk_open_app(skin))
        if apps.indices.contains(open) {
            let names = model.presetNames(for: apps[open]).prefix(6)
            set(SK_USER_PRESETS, Double(names.count))
            for (index, name) in names.enumerated() { text(SK_T_USER_PRESET, index, name) }
            sk_set_curve(skin, response(model.rack(for: apps[open])))
        } else {
            set(SK_USER_PRESETS, 0.0)
        }

        sk_set_bands(skin, -1, visual.visualisers ? model.meters.bands : Self.silence)
    }

    private static let silence = [Float](repeating: 0, count: AppMeter.bandCount)

    private func response(_ rack: EffectRack) -> [Float] {
        if let curve, curve.rack == rack { return curve.points }
        let count = Int(SK_CURVE)
        let frequencies = (0..<count).map { 25 * pow(720, Double($0) / Double(count - 1)) }
        let points = EffectMath.eqResponse(rack, at: frequencies).map { Float($0) }
        curve = (rack, points)
        return points
    }

    private func describe(_ app: MixerApp, at index: Int) {
        let rack = model.rack(for: app)
        func put<K: BinaryInteger>(_ key: K, _ value: Double, offset: Int = 0) {
            sk_set_app(skin, Int32(index), Int32(Int(key) + offset), value)
        }
        func flag<K: BinaryInteger>(_ key: K, _ value: Bool) { put(key, value ? 1 : 0) }

        text(SK_T_APP, index, app.name)
        put(SK_A_UID, Double(uid(app.id)))
        put(SK_A_VOLUME, app.volume)
        flag(SK_A_MUTE, app.isMuted)
        flag(SK_A_PLAYING, app.isPlaying)
        flag(SK_A_FX_ACTIVE, rack.isActive)
        flag(SK_A_BYPASS, rack.bypass)
        for (slot, kind) in rack.order.prefix(4).enumerated() { put(SK_A_ORDER0, Double(kind.rawValue), offset: slot) }
        flag(SK_EQ_ON, rack.eq.enabled)
        put(SK_EQ_PRE, rack.eq.preamp)
        put(SK_EQ_MIX, rack.eq.mix)
        for (band, setting) in rack.eq.bands.prefix(Int(SK_EQ)).enumerated() {
            put(SK_EQ_GAIN0, setting.gain, offset: band)
            put(SK_EQ_FREQ0, setting.frequency, offset: band)
            put(SK_EQ_Q0, setting.q, offset: band)
        }
        flag(SK_RV_ON, rack.reverb.enabled)
        put(SK_RV_ROOM, rack.reverb.room)
        put(SK_RV_DECAY, rack.reverb.decay)
        put(SK_RV_DAMP, rack.reverb.damping)
        put(SK_RV_PRE, rack.reverb.preDelay)
        put(SK_RV_MIX, rack.reverb.mix)
        flag(SK_DL_ON, rack.delay.enabled)
        flag(SK_DL_SYNC, rack.delay.synced)
        put(SK_DL_TIME, rack.delay.time)
        put(SK_DL_BPM, rack.delay.bpm)
        put(SK_DL_DIVISION, Double(NoteDivision.allCases.firstIndex(of: rack.delay.division) ?? 0))
        put(SK_DL_FEEDBACK, rack.delay.feedback)
        put(SK_DL_MIX, rack.delay.mix)
        flag(SK_DS_ON, rack.distortion.enabled)
        put(SK_DS_MODE, Double(rack.distortion.mode.rawValue))
        put(SK_DS_DRIVE, rack.distortion.drive)
        put(SK_DS_TONE, rack.distortion.tone)
        put(SK_DS_LEVEL, rack.distortion.level)
        put(SK_DS_MIX, rack.distortion.mix)

        sk_set_bands(skin, Int32(index),
                     model.visual.visualisers ? model.meters.meter(app.id).bands : Self.silence)

        if iconSlots[index] != app.id {
            iconSlots[index] = app.id
            if let icon = icon(for: app) {
                sk_set_icon(skin, Int32(index), icon)
            } else {
                sk_set_icon(skin, Int32(index), nil)
            }
        }
    }

    /// The app's own icon reduced to 16 x 16.
    private func icon(for app: MixerApp) -> [UInt8]? {
        if let cached = iconCache[app.id] { return cached }
        guard let path = app.bundlePath else { return nil }
        let image = NSWorkspace.shared.icon(forFile: path)
        var rect = CGRect(x: 0, y: 0, width: 32, height: 32)
        guard let source = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
        var bytes = [UInt8](repeating: 0, count: 16 * 16 * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: 16, height: 16, bitsPerComponent: 8,
                                          bytesPerRow: 64, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(source, in: CGRect(x: 0, y: 0, width: 16, height: 16))
            return true
        }
        guard drawn else { return nil }
        for pixel in stride(from: 0, to: bytes.count, by: 4) {
            let alpha = Int(bytes[pixel + 3])
            guard alpha > 0 else { continue }
            for channel in 0..<3 { bytes[pixel + channel] = UInt8(min(255, Int(bytes[pixel + channel]) * 255 / alpha)) }
        }
        iconCache[app.id] = bytes
        return bytes
    }

    // MARK: - Input

    /// Returns true if the press landed on a control; `dragsWindow` if it should move the window.
    func pointer<P: BinaryInteger>(_ phase: P, x: Int, y: Int) -> (hit: Bool, dragsWindow: Bool) {
        let flags = Int(sk_pointer(skin, Int32(phase), Int32(x), Int32(y)))
        carryOut()
        return (flags & Int(SK_HIT) != 0, flags & Int(SK_WINDOW_DRAG) != 0)
    }

    func wheel(x: Int, y: Int, steps: Int) {
        sk_wheel(skin, Int32(x), Int32(y), Int32(steps))
        carryOut()
    }

    func key<K: BinaryInteger>(_ key: K) -> Bool {
        let handled = sk_key(skin, Int32(key))
        carryOut()
        return handled
    }

    // MARK: - Accessibility

    struct Control: Equatable {
        var frame: CGRect      // skin pixels, from the top left
        var role: Int
        var label: String
        var value: String
    }

    var controls: [Control] {
        (0..<sk_accessible_count(skin)).compactMap { index in
            var item = SKAccessible()
            guard sk_accessible(skin, index, &item) else { return nil }
            return Control(frame: CGRect(x: Int(item.x), y: Int(item.y), width: Int(item.width), height: Int(item.height)),
                           role: Int(item.role),
                           label: item.label.map { String(cString: $0) } ?? "",
                           value: item.value.map { String(cString: $0) } ?? "")
        }
    }

    func press(_ index: Int) -> Bool {
        let done = sk_accessible_press(skin, Int32(index))
        carryOut()
        return done
    }

    func step(_ index: Int, _ direction: Int) -> Bool {
        let done = sk_accessible_step(skin, Int32(index), Int32(direction))
        carryOut()
        return done
    }

    // MARK: - Actions

    private func carryOut() {
        var action = SKAction()
        while sk_next_action(skin, &action) {
            let key = Int(action.key), index = Int(action.app), value = action.value
            switch Int(action.type) {
            case Int(SK_ACT_SET):
                apply(key, value)
            case Int(SK_ACT_SET_APP):
                if apps.indices.contains(index) { apply(key, value, to: apps[index]) }
            case Int(SK_ACT_COMMAND):
                run(key, value, apps.indices.contains(index) ? apps[index] : nil)
            case Int(SK_ACT_BEGIN), Int(SK_ACT_END):
                let began = Int(action.type) == Int(SK_ACT_BEGIN)
                if index < 0 {
                    if key == Int(SK_MASTER) { model.setEditing(MixerModel.masterID, began) }
                } else if key == Int(SK_A_VOLUME), apps.indices.contains(index) {
                    model.setEditing(apps[index].id, began)
                }
            default:
                break
            }
        }
    }

    private func apply(_ key: Int, _ value: Double) {
        let visual = model.visual
        let on = value != 0
        switch key {
        case Int(SK_MASTER): model.setMasterVolume(value)
        case Int(SK_MASTER_MUTE): if on != (model.snapshot.masterMuted ?? false) { model.toggleMasterMute() }
        case Int(SK_BACKGROUND): visual.background = value == 1 ? .custom : value == 2 ? .desktop : .sky
        case Int(SK_BG_FIT): visual.backgroundFit = on ? .fit : .fill
        case Int(SK_BG_X): visual.backgroundX = value
        case Int(SK_BG_Y): visual.backgroundY = value
        case Int(SK_BG_DIM): visual.backgroundDim = value
        case Int(SK_SIZE): visual.playerSize = Int(value)
        case Int(SK_BOUNCE_ON_OPEN): visual.bounceOnLaunch = on
        case Int(SK_FLOATY): visual.floatingPhysics = on
        case Int(SK_HOLD): visual.holdWhileHovered = on
        case Int(SK_MOVE_INTENSITY): visual.movementIntensity = value
        case Int(SK_ANIM_INTENSITY): visual.animationIntensity = value
        case Int(SK_FIREWORKS): visual.fireworks = on
        case Int(SK_SPARKS): visual.clickSparks = on
        case Int(SK_VISUALISERS): visual.visualisers = on
        case Int(SK_LISTEN_ALL): visual.listenToAll = on
        case Int(SK_REMEMBER_VOLUMES): model.rememberVolumes = on
        case Int(SK_REMEMBER_EFFECTS): model.rememberEffects = on
        case Int(SK_AUTO_ADD): model.autoDetect = on
        case Int(SK_LOGIN): model.setLaunchAtLogin(on)
        case Int(SK_START_MINIMISED): model.startMinimised = on
        default: break
        }
    }

    private func apply(_ key: Int, _ value: Double, to app: MixerApp) {
        let on = value != 0
        if key == Int(SK_A_VOLUME) {
            model.setVolume(value, for: app.id)
            return
        }
        if key == Int(SK_A_MUTE) {
            if on != app.isMuted { model.toggleMute(app) }
            return
        }
        let bands = Int(SK_EQ)
        model.updateRack(app) { rack in
            let gain = key - Int(SK_EQ_GAIN0), frequency = key - Int(SK_EQ_FREQ0), width = key - Int(SK_EQ_Q0)
            if (0..<bands).contains(gain), rack.eq.bands.indices.contains(gain) {
                rack.eq.bands[gain].gain = value
                rack.eq.enabled = true      // moving a slider is asking to hear it
            } else if (0..<bands).contains(frequency), rack.eq.bands.indices.contains(frequency) {
                rack.eq.bands[frequency].frequency = value
            } else if (0..<bands).contains(width), rack.eq.bands.indices.contains(width) {
                rack.eq.bands[width].q = value
            } else {
                switch key {
                case Int(SK_A_BYPASS): rack.bypass = on
                case Int(SK_EQ_ON): rack.eq.enabled = on
                case Int(SK_EQ_PRE): rack.eq.preamp = value
                case Int(SK_EQ_MIX): rack.eq.mix = value
                case Int(SK_RV_ON): rack.reverb.enabled = on
                case Int(SK_RV_ROOM): rack.reverb.room = value
                case Int(SK_RV_DECAY): rack.reverb.decay = value
                case Int(SK_RV_DAMP): rack.reverb.damping = value
                case Int(SK_RV_PRE): rack.reverb.preDelay = value
                case Int(SK_RV_MIX): rack.reverb.mix = value
                case Int(SK_DL_ON): rack.delay.enabled = on
                case Int(SK_DL_SYNC): rack.delay.synced = on
                case Int(SK_DL_TIME): rack.delay.time = value
                case Int(SK_DL_BPM): rack.delay.bpm = value
                case Int(SK_DL_DIVISION):
                    let all = NoteDivision.allCases
                    rack.delay.division = all[min(max(Int(value), 0), all.count - 1)]
                case Int(SK_DL_FEEDBACK): rack.delay.feedback = value
                case Int(SK_DL_MIX): rack.delay.mix = value
                case Int(SK_DS_ON): rack.distortion.enabled = on
                case Int(SK_DS_MODE): rack.distortion.mode = DistortionMode(rawValue: Int(value)) ?? .soft
                case Int(SK_DS_DRIVE): rack.distortion.drive = value
                case Int(SK_DS_TONE): rack.distortion.tone = value
                case Int(SK_DS_LEVEL): rack.distortion.level = value
                case Int(SK_DS_MIX): rack.distortion.mix = value
                default: break
                }
            }
        }
    }

    private func run(_ command: Int, _ value: Double, _ app: MixerApp?) {
        let index = Int(value)
        switch command {
        case Int(SK_C_MUTE_ALL):
            for app in model.snapshot.apps where app.isMuted != (value != 0) { model.toggleMute(app) }
        case Int(SK_C_RESET_VOLUMES): model.resetVolumes()
        case Int(SK_C_ADD_OTHER): if others.indices.contains(index) { model.addApp(others[index].id) }
        case Int(SK_C_DEVICE):
            let devices = model.snapshot.outputDevices
            if devices.indices.contains(index) { model.selectOutput(devices[index].id) }
        case Int(SK_C_CLOSE): model.closeMixer()
        case Int(SK_C_MINIMISE): model.minimiseMixer()
        case Int(SK_C_MOVE_MODE):
            if compact { model.openMixer() }
            model.motion.setMode(index == 0 ? .bounce : index == 1 ? .float : .still)
        case Int(SK_C_OPEN_OPTIONS): model.openOptions()
        case Int(SK_C_OPEN_MIXER): model.openMixer()
        case Int(SK_C_QUIT): NSApp.terminate(nil)
        case Int(SK_C_FACTORY_PRESET):
            if let app, EffectRack.factoryPresets.indices.contains(index) {
                model.updateRack(app) { $0 = EffectRack.factoryPresets[index].value }
            }
        case Int(SK_C_USER_PRESET), Int(SK_C_DELETE_PRESET):
            if let app {
                let names = model.presetNames(for: app)
                if names.indices.contains(index) {
                    if command == Int(SK_C_USER_PRESET) {
                        model.recallPreset(names[index], for: app)
                    } else {
                        model.deletePreset(names[index], for: app)
                    }
                }
            }
        case Int(SK_C_SAVE_PRESET):
            if let app, model.presetNames(for: app).count < 6 { _ = model.savePreset(for: app) }
        case Int(SK_C_EQ_PRESET):
            if let app, EQSettings.presets.indices.contains(index) {
                model.updateRack(app) { $0.eq = EQSettings.presets[index].value }
            }
        case Int(SK_C_MOVE_EFFECT_UP), Int(SK_C_MOVE_EFFECT_DOWN):
            if let app, let kind = EffectKind(rawValue: index) {
                model.updateRack(app) { $0.move(kind, by: command == Int(SK_C_MOVE_EFFECT_UP) ? -1 : 1) }
            }
        case Int(SK_C_RESET_EFFECT):
            if let app, let kind = EffectKind(rawValue: index) {
                model.updateRack(app) { rack in
                    let enabled = rack.isEnabled(kind)
                    rack.reset(kind)
                    rack.setEnabled(kind, enabled)
                }
            }
        case Int(SK_C_RESET_RACK): if let app { model.updateRack(app) { $0 = EffectRack() } }
        case Int(SK_C_RESET_ALL_EFFECTS): model.resetAllEffects()
        case Int(SK_C_CHOOSE_PICTURE):
            // The file panel runs its own event loop, so open it after this event has finished.
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.model.chooseBackground() }
            }
        case Int(SK_C_RESTORE_BACKGROUND): model.restoreDefaultBackground()
        case Int(SK_C_RESET_LOOKS): model.visual.reset()
        case Int(SK_C_PRIVACY): model.openPrivacySettings()
        case Int(SK_C_RETRY): model.retryCapture()
        case Int(SK_C_AUDIO_TEST): if !model.isTesting { model.runAudioTest() }
        case Int(SK_C_COPY_DIAGNOSTICS): model.copyDiagnostics()
        default: break
        }
    }
}
