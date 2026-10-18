import XCTest
@testable import FergusonVetPilot

final class LabNicknameTests: XCTestCase {
    func testPosterCodesAndSpeciesSpecificRequirements() throws {
        let expected=["26063999","48719999","48729999","37929999","24483999","44109999","48699999","48129999","37999999","37989999","45019999"]
        for code in expected {
            let test=try XCTUnwrap(LabworkCatalog.tests.first{$0.code==code})
            XCTAssertFalse(test.nickname.isEmpty)
            XCTAssertEqual(LabworkCatalog.search(code).map(\.code),[code])
            XCTAssertTrue(LabworkCatalog.search(test.nickname).contains{$0.code==code})
        }
        let canine=try XCTUnwrap(LabworkCatalog.tests.first{$0.code=="44109999"})
        let feline=try XCTUnwrap(LabworkCatalog.tests.first{$0.code=="45019999"})
        XCTAssertTrue(canine.amount.contains("1 mL EDTA plasma"))
        XCTAssertFalse(feline.amount.contains("plasma"))
        XCTAssertTrue(canine.components.contains("Chem 27"))
        XCTAssertTrue(feline.components.contains("Chem 25"))
        XCTAssertEqual(LabworkCatalog.search("basic wellness").filter{$0.code=="26063999"}.count,1)
    }
    @MainActor func testNicknamePersistenceRemovalAndAccountIsolation() throws {
        let owner=UUID(), other=UUID()
        let key="vetpilot."+owner.uuidString.lowercased()+".lab-nicknames.v1"
        defer {UserDefaults.standard.removeObject(forKey:key)}
        let test=try XCTUnwrap(LabworkCatalog.tests.first{$0.code=="48729999"})
        let store=WorkspaceStore();store.switchAccount(owner)
        XCTAssertEqual(store.labNickname(test),"Core Wellness")
        XCTAssertTrue(store.saveLabNickname("  Our Annual Panel  ",for:test))
        let reloaded=WorkspaceStore();reloaded.switchAccount(owner)
        XCTAssertEqual(reloaded.labNickname(test),"Our Annual Panel")
        XCTAssertEqual(LabworkCatalog.search("OUR annual",nicknames:reloaded.labNicknames).map(\.id),[test.id])
        reloaded.switchAccount(other)
        XCTAssertEqual(reloaded.labNickname(test),"Core Wellness")
        reloaded.switchAccount(owner)
        XCTAssertFalse(reloaded.saveLabNickname(String(repeating:"x",count:121),for:test))
        XCTAssertEqual(reloaded.labNickname(test),"Our Annual Panel")
        XCTAssertTrue(reloaded.saveLabNickname("",for:test))
        let cleared=WorkspaceStore();cleared.switchAccount(owner)
        XCTAssertEqual(cleared.labNickname(test),"")
        XCTAssertTrue(LabworkCatalog.search("Our Annual",nicknames:cleared.labNicknames).isEmpty)
        XCTAssertEqual(LabworkCatalog.search(test.code,nicknames:cleared.labNicknames).map(\.id),[test.id])
    }
}
