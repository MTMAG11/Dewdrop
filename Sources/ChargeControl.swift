import SwiftUI
import ObjectiveC

// MARK: - Hold charge ("run on the adapter, leave the battery alone")
//
// macOS 27 removed the old SMC switches that other apps used to stop charging. What is left is macOS's own Charge Limit
// (System Settings → Battery), which lives in a small system service. Setting that limit equal to the current level makes
// the firmware pause charging, so the Mac runs from the adapter and the battery stays where it is.
//
// Limits:
//  • macOS only accepts limits from 80 to 100 %, so holding works from 80 % upward.
//  • No admin rights are needed.
//  • The limit you had before is saved and put back when you release the hold, unplug, quit the app, or if the battery
//    starts to fall while the hold is on.

final class ChargeControl: ObservableObject {
    static let shared = ChargeControl()

    @Published private(set) var supported = false
    @Published private(set) var macLimit = 80          // macOS's Charge Limit right now
    @Published private(set) var holdLevel: Int?        // non-nil while Dewdrop is holding
    @Published var message = ""

    private var client: NSObject?
    private let msg = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "objc_msgSend")   // RTLD_DEFAULT
    private let ud = UserDefaults.standard

    private typealias FBool = @convention(c) (AnyObject, Selector) -> Bool
    private typealias FGet = @convention(c) (AnyObject, Selector, UnsafeMutablePointer<NSError?>?) -> UInt8
    private typealias FSet = @convention(c) (AnyObject, Selector, UInt8, UnsafeMutablePointer<NSError?>?) -> Bool

    init() {
        guard dlopen("/System/Library/PrivateFrameworks/PowerUI.framework/PowerUI", RTLD_NOW) != nil,
              let cls = NSClassFromString("PowerUISmartChargeClient") as? NSObject.Type,
              let obj = cls.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue() as? NSObject,
              let inst = obj.perform(NSSelectorFromString("initWithClientName:"), with: "Dewdrop")?.takeUnretainedValue() as? NSObject,
              inst.responds(to: NSSelectorFromString("setMCLLimit:error:")) else { return }
        client = inst
        refresh()
        // A previous run may have quit while holding: put the saved limit back
        if ud.bool(forKey: "chargeHold.active") { restore(silently: true) }
    }

    func refresh() {
        guard let c = client, let msg else { supported = false; return }
        supported = unsafeBitCast(msg, to: FBool.self)(c, NSSelectorFromString("isMCLSupported"))
        if supported {
            var e: NSError?
            macLimit = Int(unsafeBitCast(msg, to: FGet.self)(c, NSSelectorFromString("getMCLLimitWithError:"), &e))
        }
    }

    private func setLimit(_ v: Int) -> String? {              // nil = success, otherwise a readable reason
        guard let c = client, let msg else { return "Charge Limit service not available" }
        var e: NSError?
        let ok = unsafeBitCast(msg, to: FSet.self)(c, NSSelectorFromString("setMCLLimit:error:"), UInt8(v), &e)
        if ok { macLimit = v; return nil }
        return e?.localizedDescription ?? "macOS refused the limit"
    }

    // MARK: actions

    /// Pause charging at the current level (needs to be plugged in and at 80 % or more)
    func hold(_ i: BatteryInfo) {
        refresh()
        guard supported else { message = "This Mac doesn't expose macOS's Charge Limit."; return }
        guard i.pluggedIn else { message = "Plug in first."; return }
        guard i.percent >= 80 else { message = "macOS can only pause charging from 80% upward. It will keep charging until then."; return }
        guard i.percent < 100 else { message = "The battery is already full."; return }
        if holdLevel == nil && !ud.bool(forKey: "chargeHold.active") { ud.set(macLimit, forKey: "chargeHold.original") }   // remember what to put back
        ud.set(true, forKey: "chargeHold.active")
        if let err = setLimit(i.percent) {
            message = "macOS refused: \(err)"
            ud.set(false, forKey: "chargeHold.active")
            return
        }
        holdLevel = i.percent
        message = "Holding at \(i.percent)%. The Mac runs from the adapter and the battery is left alone."
    }

    func release(_ reason: String = "Hold released. Charging is back to your normal limit.") {
        restore(silently: false, reason: reason)
    }

    private func restore(silently: Bool, reason: String = "") {
        let saved = ud.integer(forKey: "chargeHold.original")
        let original = (80...100).contains(saved) ? saved : 80
        if let err = setLimit(original) { if !silently { message = "Could not restore your limit: \(err)" }; return }
        holdLevel = nil
        ud.set(false, forKey: "chargeHold.active")
        if !silently { message = reason }
    }

    func toggle(_ i: BatteryInfo) { holdLevel == nil ? hold(i) : release() }

    /// Called on every battery reading: end the hold if it stops making sense
    func guardHold(_ i: BatteryInfo) {
        guard let h = holdLevel else { return }
        if !i.pluggedIn { release("Unplugged, so the hold ended. Your normal charge limit is back.") }
        else if i.percent < h - 2 { release("The battery started to fall while holding (the Mac needs more than the charger gives), so charging resumed.") }
    }

    /// One line for the UI, plus whether the button can be used
    func status(_ i: BatteryInfo) -> (text: String, enabled: Bool) {
        if !supported { return ("Not available on this Mac.", false) }
        if let h = holdLevel { return ("Holding at \(h)%. Running on the adapter, battery left alone.", true) }
        if !i.pluggedIn { return ("Plug in to use. Pauses charging at the current level.", false) }
        if i.percent < 80 { return ("Available from 80%. macOS won't pause charging below that.", false) }
        if i.percent >= 100 { return ("The battery is full.", false) }
        return ("Pauses charging at \(i.percent)% so the Mac runs from the adapter only. Uses macOS's Charge Limit (now \(macLimit)%).", true)
    }
}

/// The button, as a row
struct ChargeHoldRow: View {
    @ObservedObject var cc = ChargeControl.shared
    @ObservedObject var batt: Monitor
    var body: some View {
        let s = cc.status(batt.info)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Image(systemName: cc.holdLevel == nil ? "pause.circle" : "pause.circle.fill").font(.system(size: 15, weight: .semibold)).frame(width: 22)
                    .foregroundStyle(cc.holdLevel == nil ? Color.white : jgreen)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Hold charge (computer only)").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    Text(s.text).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Toggle("", isOn: Binding(get: { cc.holdLevel != nil }, set: { _ in cc.toggle(batt.info) }))
                    .labelsHidden().toggleStyle(.switch).tint(jgreen).disabled(!s.enabled)
            }
            if !cc.message.isEmpty {
                Text(cc.message).font(.system(size: 11)).foregroundStyle(jgreen.opacity(0.9)).padding(.leading, 34).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }
}
