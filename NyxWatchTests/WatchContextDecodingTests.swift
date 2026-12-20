import Foundation
import Testing
@testable import NyxWatch

/// The context as it arrives on the wrist (`WatchContext(dictionary:)`): what the iPhone encodes
/// decodes on the watch to the same values; a context from an older iPhone, missing fields added
/// since, still decodes with each missing field at its "as before" value; and a malformed one never
/// crashes: the whole context is refused only when its version, time sent or starting park is
/// unreadable, and anything else that does not decode costs only itself.
@Suite struct WatchContextDecodingTests {
    static let sent = WatchReloadTests.sent

    /// The encoded context as a JSON object, to take fields out or break them as an older or a
    /// damaged sender would.
    static func object(_ context: WatchContext) throws -> [String: Any] {
        let data = try #require(context.data)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
    static func decode(_ object: [String: Any]) throws -> WatchContext? {
        WatchContext(dictionary: [WatchContext.key: try JSONSerialization.data(withJSONObject: object)])
    }

    /// Everything the iPhone sends reaches the watch unchanged, and the forecasts it rebuilds on
    /// arrival are the iPhone's hours and clouds, so the wrist scores the same night the same way.
    @Test func whatTheIPhoneSendsDecodesToTheSameValues() throws {
        let sent = try WatchReloadTests.base().context
        let received = try #require(WatchContext(dictionary: sent.dictionary))
        #expect(received == sent)
        #expect(received.readsSameOnFaces(as: sent))
        // Not sent, rebuilt: the expanded forecast and smoke match the iPhone's own.
        let forecast = try #require(received.cloudForecasts["jotr"])
        let original = try #require(sent.cloudForecasts["jotr"])
        #expect(forecast.times == original.times && forecast.clouds == original.clouds && forecast.updated == original.updated)
        #expect(received.forecastDetails["jotr"]?.air?.values == sent.forecastDetails["jotr"]?.air?.values)
        #expect(received.forecastDetails["jotr"]?.air != nil)
        // The spot's usual clouds join the climate the wrist scores with.
        let spot = try #require(received.places.first)
        let usual = try #require(received.climate.typical(spot, on: sent.sent))
        #expect(usual.cloud == 30 && usual.estimated)
    }

    /// The oldest context the watch reads (version, time sent and starting park only) decodes, with
    /// every later field at the value that keeps the wrist saying what it said before that field existed.
    @Test func anOldIPhonesContextDecodesWithEveryNewerFieldAsBefore() throws {
        let oldest: [String: Any] = ["version": 1, "sent": Self.sent.timeIntervalSinceReferenceDate, "homeParkID": "jotr"]
        let context = try #require(try Self.decode(oldest))
        #expect(context.homeParkID == "jotr")
        #expect(context.sent == Self.sent)
        #expect(context.sequence == nil)
        #expect(context.savedParkIDs.isEmpty && context.forecasts.isEmpty && context.closures.isEmpty && context.places.isEmpty)
        #expect(context.tonightParkID == nil && context.tonightNight == nil)
        #expect(!context.nightVision && !context.brighterRed && !context.forecastsOff && !context.alertsOff && !context.smokeOff && !context.alertsBusy)
        #expect(context.checkedParkIDs == nil && context.alertsRefusal == nil && context.dusk == nil && context.aurora == nil)
        // No data version: nothing to compare, so no face says the versions differ.
        #expect(context.dataVersion == nil && !context.dataDiffers)
    }

    /// A context from an iPhone a few versions back (no count, no danger alerts, no forecasts switch,
    /// no night for Tonight's pick, no aurora, no dusk place) keeps everything it did send.
    @Test func aContextMissingTheNewestFieldsKeepsTheRest() throws {
        let full = try WatchReloadTests.base().context
        var object = try Self.object(full)
        for key in ["sequence", "dangers", "forecastsOff", "tonightNight", "aurora", "dusk", "checkedParkIDs", "alertsRefusal"] { object[key] = nil }
        let context = try #require(try Self.decode(object))
        #expect(context.sequence == nil && context.dangers.isEmpty && context.tonightNight == nil && context.aurora == nil && context.dusk == nil)
        #expect(context.checkedParkIDs == nil && context.alertsRefusal == nil)
        #expect(context.savedParkIDs == full.savedParkIDs && context.forecasts == full.forecasts && context.details == full.details)
        #expect(context.closures == full.closures && context.places == full.places && context.tonightParkID == full.tonightParkID)
        // A key from a newer iPhone that this watch does not know is ignored.
        object["somethingNewer"] = ["a": 1]
        #expect(try Self.decode(object) != nil)
    }

    /// A malformed context never crashes the wrist: what cannot be trusted at all (no starting park,
    /// no time sent, an unknown version, not JSON, not data) is refused, and the watch keeps the
    /// context it holds.
    @Test func anUnreadableContextIsRefusedWhole() throws {
        let object = try Self.object(try WatchReloadTests.base().context)
        for key in ["version", "sent", "homeParkID"] {
            var broken = object
            broken[key] = nil
            #expect(try Self.decode(broken) == nil, "without \(key)")
        }
        var wrongType = object
        wrongType["homeParkID"] = 7
        #expect(try Self.decode(wrongType) == nil)
        var tooOld = object
        tooOld["version"] = WatchContext.minimumVersion - 1
        #expect(try Self.decode(tooOld) == nil)
        #expect(WatchContext(dictionary: [WatchContext.key: Data("not json".utf8)]) == nil)
        #expect(WatchContext(dictionary: [WatchContext.key: "not data"]) == nil)
        #expect(WatchContext(dictionary: [:]) == nil)
        // Control: the same object, untouched, decodes.
        #expect(try Self.decode(object) != nil)
    }

    /// Anything else that does not decode costs only itself: one park's broken forecast leaves that
    /// park on its usual clouds and the others on theirs; a broken spot is left out, never the
    /// context; a dusk place that is not a real place is dropped; a broken switch reads as before.
    @Test func aBrokenFieldCostsOnlyItself() throws {
        let full = try WatchReloadTests.base().context
        var object = try Self.object(full)
        var forecasts = try #require(object["forecasts"] as? [String: Any])
        forecasts["deva"] = ["updated": "yesterday"]
        object["forecasts"] = forecasts
        var places = try #require(object["places"] as? [Any])
        places.append(["id": 3])
        object["places"] = places
        object["dusk"] = [200.0, -116.2]
        object["forecastsOff"] = "yes"
        object["ranges"] = "none"
        object["aurora"] = ["updated": []]
        let context = try #require(try Self.decode(object))
        #expect(context.forecasts["deva"] == nil)
        #expect(context.forecasts["jotr"] == full.forecasts["jotr"])
        #expect(context.places == full.places)
        #expect(context.dusk == nil)
        #expect(!context.forecastsOff)
        #expect(context.ranges.isEmpty && context.aurora == nil)
        #expect(context.savedParkIDs == full.savedParkIDs && context.closures == full.closures)
        // The whole forecasts field broken: no park has clouds, and the context still stands.
        object["forecasts"] = "broken"
        #expect(try Self.decode(object)?.forecasts.isEmpty == true)
    }

    /// Tonight's night means nothing without Tonight's pick: sent alone it is dropped, so no face
    /// follows a night for a place nobody picked.
    @Test func aNightWithoutTonightsPickIsDropped() throws {
        var object = try Self.object(try WatchReloadTests.base().context)
        object["tonightParkID"] = nil
        let context = try #require(try Self.decode(object))
        #expect(context.tonightParkID == nil && context.tonightNight == nil)
    }
}
