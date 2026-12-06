import Foundation
import Testing
@testable import Nyx

/// Ask Nyx's records under a checked answer: the cited ones first under their own numbers, the rest
/// folded, and one list whenever nothing real is cited.
struct GuideRecordOrderTests {
    @Test func citedRecordsLeadInTheModelsOrder() throws {
        let order=try #require(GuideRecords.order(count:11,citations:[7,2,7]))
        #expect(order.cited==[2,7])
        #expect(order.folded==[0,1,3,4,5,6,8,9,10])
    }
    @Test func citationsOutsideTheRecordsAreIgnored() throws {
        let order=try #require(GuideRecords.order(count:3,citations:[-1,1,3,99]))
        #expect(order.cited==[1])
        #expect(order.folded==[0,2])
        #expect(GuideRecords.order(count:3,citations:[-1,3,99])==nil,"Only missing records cited: one list")
    }
    @Test func nothingCitedKeepsOneList() {
        #expect(GuideRecords.order(count:5,citations:[])==nil)
        #expect(GuideRecords.order(count:0,citations:[0])==nil)
    }
    @Test func everyRecordCitedFoldsNothing() throws {
        let order=try #require(GuideRecords.order(count:3,citations:[0,1,2]))
        #expect(order.cited==[0,1,2])
        #expect(order.folded.isEmpty,"No disclosure when nothing is left to fold")
    }
    /// A park's closure and access note on its first record as shown, not on each of its nights:
    /// a cited later night of Channel Islands says them, its earlier, folded night does not.
    @MainActor @Test func eachParkSaysItsPlaceOnce() throws {
        let chis=try park("chis"), jotr=try park("jotr"), tonight=Date(timeIntervalSince1970:1_796_500_000)
        let records=[chis,jotr,chis,chis].map { GuideRecord("\($0.shortName); score 80/100 Excellent",parks:[chis,jotr],tonight:{ _ in tonight }) }
        #expect(records.map(\.park?.id)==["chis","jotr","chis","chis"])
        #expect(GuideRecords.firstPerPark(records,shown:[0,1,2,3])==[0,1])
        let order=try #require(GuideRecords.order(count:4,citations:[2]))
        #expect(GuideRecords.firstPerPark(records,shown:order.cited+order.folded)==[2,1])
    }
    @Test func oneFoldedRecordIsSingular() throws {
        let order=try #require(GuideRecords.order(count:2,citations:[0]))
        #expect(order.folded.count==1)
        func text(_ value:String.LocalizationValue,_ language:String)->String {
            String(localized:LocalizedStringResource(value,locale:Locale(identifier:language),bundle:.atURL(Bundle.main.bundleURL)))
        }
        #expect(text("\(order.folded.count) other records","en")=="1 other record")
        #expect(text("\(order.folded.count) other records","es")=="1 registro más")
        #expect(text("\(3) other records","es")=="3 registros más")
    }
}
