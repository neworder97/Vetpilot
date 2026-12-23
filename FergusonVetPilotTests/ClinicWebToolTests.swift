import XCTest
import WebKit
import UIKit
@testable import FergusonVetPilot

@MainActor
final class ClinicWebToolTests: XCTestCase {
    private func waitFor(_ expression: String, in view: WKWebView) async throws {
        for _ in 0..<100 {
            if (try? await view.evaluateJavaScript(expression) as? Bool) == true { return }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTFail("Tool did not render: \(expression)")
    }
    func testBloodworkLoadsAllRowsOfflineAndSpeciesChanges() async throws {
        let coordinator = ClinicWebTool.Coordinator(page: "blood")
        let view = coordinator.makeWebView()
        defer { ClinicWebTool.dismantleUIView(view, coordinator: coordinator) }
        try await waitFor("document.querySelectorAll('#list article').length === 53", in: view)
        let dog = try await view.evaluateJavaScript("document.querySelector('#list article').textContent") as? String
        XCTAssertTrue(dog?.contains("5.84–8.95") == true)
        _ = try await view.evaluateJavaScript("document.getElementById('cat').click()")
        let cat = try await view.evaluateJavaScript("document.querySelector('#list article').textContent") as? String
        XCTAssertTrue(cat?.contains("7.12–11.46") == true)
        _ = try await view.evaluateJavaScript("document.getElementById('extra').click()")
        let extra = try await view.evaluateJavaScript("document.querySelector('#list').textContent") as? String
        XCTAssertTrue(extra?.contains("NT-proBNP") == true)
        XCTAssertTrue(extra?.contains("≥ 100") == true)
    }
    func testPillToolRendersProcessesPhotoAndAllowsManualCorrection() async throws {
        let coordinator = ClinicWebTool.Coordinator(page: "pills")
        let view = coordinator.makeWebView()
        defer { ClinicWebTool.dismantleUIView(view, coordinator: coordinator) }
        try await waitFor("typeof window.vetPilotImage === 'function' && document.getElementById('start').textContent === 'Live camera'", in: view)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 320, height: 240), format: format).image { ctx in
            UIColor.black.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 320, height: 240))
            UIColor.white.setFill()
            for x in [50, 140, 230] { ctx.cgContext.fillEllipse(in: CGRect(x: CGFloat(x), y: 90, width: 34, height: 34)) }
        }
        let jpeg = try XCTUnwrap(image.jpegData(compressionQuality: 0.95))
        _ = try await view.callAsyncJavaScript("await window.vetPilotImage(jpeg,0,false)", arguments: ["jpeg":jpeg.base64EncodedString()], in: nil, contentWorld: .page)
        try await waitFor("document.getElementById('count').textContent === '3' && !document.querySelector('canvas').hidden", in: view)
        _ = try await view.evaluateJavaScript("marks=corrected(marks,67,107,radius());manual=true;draw()")
        try await waitFor("document.getElementById('count').textContent === '2'", in: view)
    }
}
