import AppKit
import Foundation
import XCTest
@testable import call_analyzer_lookup

final class LookupTests: XCTestCase {
    func testSheetCopyTargetsAndLimits() {
        XCTAssertTrue(SheetCopy.supports(bundleID: "com.larksuite.larkApp", title: ""))
        XCTAssertTrue(SheetCopy.supports(bundleID: "com.microsoft.Excel", title: ""))
        XCTAssertTrue(SheetCopy.supports(bundleID: "com.apple.Safari", title: "Demo - Lark Sheets"))
        XCTAssertTrue(SheetCopy.supports(bundleID: "com.google.Chrome", title: ""))
        XCTAssertTrue(SheetCopy.supports(bundleID: "com.apple.Safari", title: "Demo"))
        XCTAssertFalse(SheetCopy.supports(bundleID: "com.apple.Terminal", title: "Demo"))
        XCTAssertEqual(SheetCopy.singleLine("  学习\r\n"), "学习")
        XCTAssertNil(SheetCopy.singleLine("甲\t乙"))
        XCTAssertNil(SheetCopy.singleLine("甲\n乙"))
        XCTAssertNil(SheetCopy.singleLine(String(repeating: "甲", count: 257)))
    }

    @MainActor
    func testSheetCopyReadsFreshTextAndRestoresClipboard() async {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let item = NSPasteboardItem()
        item.setString("old", forType: .string)
        item.setString("<b>old</b>", forType: .html)
        board.writeObjects([item])
        let result = await SheetCopy.readFreshText(from: board, isFrontmost: { true }) {
            board.clearContents()
            board.setString("学习", forType: .string)
        }
        XCTAssertEqual(result, "学习")
        XCTAssertEqual(board.string(forType: .string), "old")
        XCTAssertEqual(board.string(forType: .html), "<b>old</b>")
        let stale = await SheetCopy.readFreshText(from: board, isFrontmost: { true }, copy: {})
        XCTAssertNil(stale)
        let changed = await SheetCopy.readFreshText(from: board, isFrontmost: { false }) {
            XCTFail("Copy must not run after a focus change")
        }
        XCTAssertNil(changed)
        let secure = await SheetCopy.readFreshText(from: board, canCopy: { false }, isFrontmost: { true }) {
            XCTFail("Copy must not run if focus moved to a secure field")
        }
        XCTAssertNil(secure)
    }

    @MainActor
    func testMultilineCardFieldFitsUnfocusedTextAndRefitsAfterChanges() {
        let value = String(repeating: "这个功能模块主要处理侧能相关的计算。", count: 15)
        let field = MultilineCardTextField(value: value)
        field.font = .systemFont(ofSize: 12)
        field.isBezeled = false
        field.isBordered = false
        field.translatesAutoresizingMaskIntoConstraints = false

        let box = NSView(frame: NSRect(x: 0, y: 0, width: 296, height: 300))
        box.addSubview(field)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            field.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            field.topAnchor.constraint(equalTo: box.topAnchor),
        ])

        func fit() -> CGFloat {
            box.layoutSubtreeIfNeeded()
            field.fitHeightToWidth()
            box.layoutSubtreeIfNeeded()
            return field.bounds.height
        }

        XCTAssertEqual(field.maximumNumberOfLines, 0)
        XCTAssertNil(field.currentEditor())
        let initialHeight = fit()
        XCTAssertGreaterThan(initialHeight, 96)

        box.setFrameSize(NSSize(width: 216, height: 300))
        XCTAssertGreaterThan(fit(), initialHeight)

        field.stringValue = "短句。"
        XCTAssertEqual(fit(), 24)
    }

    func testLookupRequestRoundTripsAsJSON() throws {
        let request = LookupRequest(
            id: "1",
            surface: "行",
            context: "去银行",
            bounds: SelectionBounds(x: 1, y: 2, width: 3, height: 4)
        )

        let data = try JSONEncoder().encode(request)
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        XCTAssertEqual(object["type"] as? String, "lookup")
        XCTAssertEqual(object["surface"] as? String, "行")
        XCTAssertEqual(object["context"] as? String, "去银行")

        let decoded = try JSONDecoder().decode(LookupRequest.self, from: data)
        XCTAssertEqual(decoded.id, request.id)
        XCTAssertEqual(decoded.surface, request.surface)
        XCTAssertEqual(decoded.context, request.context)
        XCTAssertEqual(decoded.bounds?.width, request.bounds?.width)
    }

    func testParentErrorMessageDecodesDetailAndOmitsWhenMissing() throws {
        let withDetail = Data(
            #"{"type":"error","id":"4","message":"Couldn't add this word.","detail":"OpenRouter HTTP 404: No endpoints found."}"#
                .utf8
        )
        let decodedWithDetail = try JSONDecoder().decode(ParentMessage.self, from: withDetail)
        XCTAssertEqual(decodedWithDetail.type, "error")
        XCTAssertEqual(decodedWithDetail.id, "4")
        XCTAssertEqual(decodedWithDetail.message, "Couldn't add this word.")
        XCTAssertEqual(decodedWithDetail.detail, "OpenRouter HTTP 404: No endpoints found.")

        let withoutDetail = Data(
            #"{"type":"error","id":"5","message":"Couldn't add this word."}"#.utf8
        )
        let decodedWithoutDetail = try JSONDecoder().decode(ParentMessage.self, from: withoutDetail)
        XCTAssertEqual(decodedWithoutDetail.message, "Couldn't add this word.")
        XCTAssertNil(decodedWithoutDetail.detail)
    }

    func testRegenerateRequestEncodesFieldsAndOptionalInstruction() throws {
        let request = RegenerateRequest(
            id: "9",
            fields: CardFields(
                simplified: "学习",
                traditional: "學習",
                pinyin: "xué xí",
                meaning: "to study",
                example: "我学习中文。",
                examplePinyin: "wǒ xué xí zhōng wén",
                exampleTranslation: "I study Chinese.",
                tags: ["daily"],
                aiGenerated: true
            ),
            instruction: "use a more casual spoken example"
        )
        let data = try JSONEncoder().encode(request)
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        XCTAssertEqual(object["type"] as? String, "regenerate")
        XCTAssertEqual(object["id"] as? String, "9")
        XCTAssertEqual(object["instruction"] as? String, "use a more casual spoken example")
        let fields = try XCTUnwrap(object["fields"] as? [String: Any])
        XCTAssertEqual(fields["simplified"] as? String, "学习")
    }
}
