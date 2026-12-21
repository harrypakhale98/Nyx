import Foundation
import Testing
@testable import Nyx

/// What Settings and About the data say in figures and names.
@MainActor struct SettingsWordsTests {
    /// A difference in temperature scales and never gains 32.
    @Test(arguments:[(1.0,"1","2"),(2,"2","4"),(3,"3","5"),(4,"4","7"),(7,"7","13")])
    func aDifferenceIsSaidInTheReadersUnits(celsius:Double,metric:String,us:String) {
        func number(_ locale:String)->String { NightClimate.difference(celsius,locale:Locale(identifier:locale)) }
        for locale in ["de_DE","fr_FR","ja_JP","en_GB"] {
            #expect(number(locale).filter(\.isNumber) == metric && number(locale).contains("C"))
        }
        #expect(number("en_US").filter(\.isNumber) == us && number("en_US").contains("F"))
    }
    /// Only a saved place that closes at night is named, and with none the line is not there.
    @Test func settingsNamesTheSavedParksWithNoReminders() throws {
        let parks=try ParkData.load()
        func park(_ id:String) throws->Park { try #require(parks.first { $0.id == id }) }
        #expect(NotificationScheduler.withoutReminders([]) == nil)
        #expect(NotificationScheduler.withoutReminders([try park("jotr")]) == nil)
        let closing=[try park("pefo"),try park("whsa")]
        let line=try #require(NotificationScheduler.withoutReminders([try park("jotr")]+closing))
        #expect(line.hasPrefix("A saved place that closes at night"))
        for one in closing { #expect(line.contains(one.shortName)) }
        #expect(!line.contains(try park("jotr").shortName))
    }
}
