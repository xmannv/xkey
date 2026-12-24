//
//  TranslationProviderTests.swift
//  XKeyTests
//
//  Offline unit tests and live integration tests for Translation Providers
//

import XCTest
@testable import XKey

final class TranslationProviderIntegrationTests: XCTestCase {
    
    // MARK: - Test Configuration
    
    // Test text samples
    let englishText = "Hello, how are you?"
    let vietnameseText = "Xin chào, bạn khỏe không?"
    let chineseText = "你好，你好吗？"
    let shortText = "Hello"
    
    // Timeout for network requests
    let networkTimeout: TimeInterval = 15.0
    
    // MARK: - Google Translate Tests
    
    func testGoogleTranslate_EnglishToVietnamese() async throws {
        let provider = GoogleTranslateProvider()
        
        let result = try await provider.translate(
            text: englishText,
            from: "en",
            to: "vi"
        )
        
        XCTAssertFalse(result.translatedText.isEmpty, "Translation should not be empty")
        XCTAssertEqual(result.providerName, "Google Translate")
        XCTAssertEqual(result.targetLanguage, "vi")
        XCTAssertEqual(result.originalText, englishText)
        
        print("✅ Google Translate: '\(englishText)' → '\(result.translatedText)'")
    }
    
    func testGoogleTranslate_AutoDetect() async throws {
        let provider = GoogleTranslateProvider()
        
        let result = try await provider.translate(
            text: vietnameseText,
            from: "auto",
            to: "en"
        )
        
        XCTAssertFalse(result.translatedText.isEmpty, "Translation should not be empty")
        XCTAssertNotNil(result.sourceLanguage, "Should detect source language")
        
        print("✅ Google Translate (auto-detect): '\(vietnameseText)' → '\(result.translatedText)' (detected: \(result.sourceLanguage ?? "unknown"))")
    }
    
    // MARK: - Tencent TranSmart Tests
    
    func testTencentTransmart_EnglishToVietnamese() async throws {
        let provider = TencentTransmartProvider()
        
        let result = try await provider.translate(
            text: englishText,
            from: "en",
            to: "vi"
        )
        
        XCTAssertFalse(result.translatedText.isEmpty, "Translation should not be empty")
        XCTAssertEqual(result.providerName, "Tencent TranSmart")
        
        print("✅ Tencent TranSmart: '\(englishText)' → '\(result.translatedText)'")
    }
    
    func testTencentTransmart_EnglishToChinese() async throws {
        let provider = TencentTransmartProvider()
        
        let result = try await provider.translate(
            text: englishText,
            from: "en",
            to: "zh"
        )
        
        XCTAssertFalse(result.translatedText.isEmpty, "Translation should not be empty")
        
        // Check for Chinese characters
        let containsChinese = result.translatedText.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)
        }
        XCTAssertTrue(containsChinese, "Result should contain Chinese characters")
        
        print("✅ Tencent TranSmart (to Chinese): '\(englishText)' → '\(result.translatedText)'")
    }
    
    // MARK: - Volcano Engine Tests
    
    func testVolcanoEngine_EnglishToVietnamese() async throws {
        let provider = VolcanoEngineProvider()
        
        let result = try await provider.translate(
            text: englishText,
            from: "en",
            to: "vi"
        )
        
        XCTAssertFalse(result.translatedText.isEmpty, "Translation should not be empty")
        XCTAssertEqual(result.providerName, "Volcano Engine")
        
        print("✅ Volcano Engine: '\(englishText)' → '\(result.translatedText)'")
    }
    
    func testVolcanoEngine_EnglishToChinese() async throws {
        let provider = VolcanoEngineProvider()
        
        let result = try await provider.translate(
            text: englishText,
            from: "en",
            to: "zh"
        )
        
        XCTAssertFalse(result.translatedText.isEmpty, "Translation should not be empty")
        
        print("✅ Volcano Engine (to Chinese): '\(englishText)' → '\(result.translatedText)'")
    }
    
    // MARK: - Translation Service Tests
    
    func testTranslationService_Fallback() async throws {
        let service = TranslationService.shared
        
        // This tests the fallback mechanism - if first provider fails, try next
        let result = try await service.translate(
            text: shortText,
            from: "en",
            to: "vi"
        )
        
        XCTAssertFalse(result.translatedText.isEmpty, "Translation should not be empty")
        
        print("✅ TranslationService: '\(shortText)' → '\(result.translatedText)' (via \(result.providerName))")
    }
    
    // MARK: - Comparison Tests
    
    func testAllProviders_CompareResults() async {
        let testText = "Good morning, how are you today?"
        let providers: [TranslationProvider] = [
            GoogleTranslateProvider(),
            TencentTransmartProvider(),
            VolcanoEngineProvider()
        ]
        
        print("\n📊 Comparison Test: '\(testText)' → Vietnamese\n")
        print(String(repeating: "-", count: 80))
        
        var successCount = 0
        var failCount = 0
        
        for provider in providers {
            do {
                let startTime = Date()
                let result = try await provider.translate(
                    text: testText,
                    from: "en",
                    to: "vi"
                )
                let elapsed = Date().timeIntervalSince(startTime)
                
                print("✅ \(provider.name.padding(toLength: 20, withPad: " ", startingAt: 0)) | \(String(format: "%.2fs", elapsed)) | \(result.translatedText)")
                successCount += 1
            } catch {
                print("❌ \(provider.name.padding(toLength: 20, withPad: " ", startingAt: 0)) | FAILED | \(error.localizedDescription)")
                failCount += 1
            }
        }
        
        print(String(repeating: "-", count: 80))
        print("📈 Results: \(successCount) succeeded, \(failCount) failed\n")
        
        // All 3 providers should work
        XCTAssertGreaterThanOrEqual(successCount, 3, "All 3 providers should work")
    }
    
    // MARK: - Performance Tests
    
    func testPerformance_GoogleTranslate() async throws {
        let provider = GoogleTranslateProvider()
        
        let startTime = Date()
        _ = try await provider.translate(text: shortText, from: "en", to: "vi")
        let elapsed = Date().timeIntervalSince(startTime)
        
        print("⏱️ Google Translate response time: \(String(format: "%.2f", elapsed))s")
        XCTAssertLessThan(elapsed, networkTimeout, "Should complete within timeout")
    }
}

final class TranslationProviderTests: XCTestCase {
    func testGoogleTranslate_EmptyText() async {
        let provider = GoogleTranslateProvider()

        do {
            _ = try await provider.translate(text: "", from: "en", to: "vi")
            XCTFail("Should throw error for empty text")
        } catch let error as TranslationError {
            XCTAssertEqual(error, TranslationError.emptyText)
            print("✅ Google Translate correctly rejects empty text")
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func testTranslationService_AllProvidersRegistered() {
        let service = TranslationService.shared

        // Check that all providers are registered
        let providers = service.sortedProviders

        XCTAssertGreaterThanOrEqual(providers.count, 3, "Should have at least 3 providers")

        let providerNames = providers.map { $0.name }
        XCTAssertTrue(providerNames.contains("Google Translate"), "Should include Google Translate")
        XCTAssertTrue(providerNames.contains("Tencent TranSmart"), "Should include Tencent TranSmart")
        XCTAssertTrue(providerNames.contains("Volcano Engine"), "Should include Volcano Engine")
        XCTAssertTrue(providerNames.contains("AI Agent CLI"), "Should include AI Agent CLI")
        XCTAssertTrue(providerNames.contains("Local AI Model"), "Should include Local AI Model")

        print("✅ All providers registered: \(providerNames.joined(separator: ", "))")
    }

    // MARK: - Local AI

    func testLocalAIProvidersAreOffByDefault() {
        XCTAssertFalse(AgentCLITranslateProvider().isEnabled)
        XCTAssertFalse(LocalModelTranslateProvider().isEnabled)
    }

    func testAgentCLIRunsWithoutTools() {
        let claude = AgentCLI.claude.arguments(system: "SYS", model: "haiku")
        XCTAssertEqual(claude.firstIndex(of: "--tools").map { claude[$0 + 1] }, "")
        XCTAssertEqual(claude.suffix(2), ["--model", "haiku"])
        XCTAssertTrue(claude.contains("--restricted"))

        let codex = AgentCLI.codex.arguments(system: "SYS", model: "")
        XCTAssertTrue(codex.contains("read-only"))
        XCTAssertTrue(codex.contains("shell_tool"))
        XCTAssertTrue(codex.contains("developer_instructions=SYS"))
        XCTAssertFalse(codex.contains("--model"))
        XCTAssertEqual(codex.last, "-")
    }

    /// Claude Code attaches the file named by `@/path` and runs a leading `/command` by itself.
    func testAgentInputCannotTriggerFileOrCommandExpansion() {
        let text = "/cost @/etc/hosts a@b.vn"
        let encoded = AgentCLI.encode(text)
        XCTAssertFalse(encoded.contains("@"))
        XCTAssertFalse(encoded.hasPrefix("/"))
        XCTAssertTrue(AgentCLI.decode(encoded).contains(text))
    }

    func testCleanRemovesOnlyLeadingThoughts() {
        XCTAssertEqual(LocalAIPrompt.clean("<think>a\nb</think>\n\nXin chào\n", original: "Hello"), "Xin chào")
        XCTAssertEqual(LocalAIPrompt.clean("Thẻ <think>x</think>", original: "x"), "Thẻ <think>x</think>")
    }

    func testCleanKeepsWhitespaceAroundOriginal() {
        XCTAssertEqual(LocalAIPrompt.clean("Xin chào", original: "  Hello\r\n\n"), "  Xin chào\r\n\n")
    }

    func testProvidersAddedByAnUpdateGoLastAndOffForSavedConfigs() throws {
        let saved = try JSONEncoder().encode([
            TranslationProviderConfig(id: "volcano_engine", priority: 0),
            TranslationProviderConfig(id: "google_translate", priority: 1),
            TranslationProviderConfig(id: "tencent_transmart", isEnabled: false, priority: 2)
        ])
        let service = TranslationService(loadConfigData: { saved }, saveConfigData: { _ in })

        XCTAssertEqual(service.sortedProviders.map(\.id),
                       ["volcano_engine", "google_translate", "tencent_transmart", "agent_cli", "local_model"])
        XCTAssertEqual(service.enabledProviders.map(\.id), ["volcano_engine", "google_translate"])
        XCTAssertFalse(service.isProviderEnabled("agent_cli"))
    }

    func testMovedProviderIsTriedInItsNewPlaceAfterRelaunch() {
        var stored: Data?
        let makeService = { TranslationService(loadConfigData: { stored }, saveConfigData: { stored = $0 }) }
        let service = makeService()
        service.setProviderEnabled("agent_cli", enabled: true)
        service.setProviderOrder(["agent_cli", "google_translate", "tencent_transmart", "volcano_engine", "local_model"])

        XCTAssertEqual(makeService().enabledProviders.map(\.id),
                       ["agent_cli", "google_translate", "tencent_transmart", "volcano_engine"])
    }

    func testSmartSwitchIsOffByDefault() {
        XCTAssertFalse(Preferences().smartSwitchEnabled)
    }

    func testLocalServerAddress() {
        let address = { LocalModelTranslateProvider.baseURL(from: $0)?.absoluteString }
        XCTAssertEqual(address("http://localhost:11434"), "http://localhost:11434/v1")
        XCTAssertEqual(address(" http://localhost:1234/v1 "), "http://localhost:1234/v1")
        XCTAssertNil(address("localhost:11434"))
        XCTAssertEqual(address(""), LocalModelTranslateProvider.defaultServerURL)
    }

    func testCommandRunnerPassesInputAndSurvivesLargeOutput() throws {
        let text = String(repeating: "Xin chào\n", count: 50_000)
        let output = try CommandRunner.run(URL(fileURLWithPath: "/bin/cat"), arguments: [], input: text,
                                           path: "/usr/bin:/bin", timeout: 10)
        XCTAssertEqual(output.status, 0)
        XCTAssertEqual(output.stdout, text)
    }

    func testCommandRunnerSurvivesToolThatIgnoresInput() throws {
        let text = String(repeating: "x", count: 1_000_000)
        let output = try CommandRunner.run(URL(fileURLWithPath: "/usr/bin/false"), arguments: [], input: text,
                                           path: "/usr/bin:/bin", timeout: 10)
        XCTAssertEqual(output.status, 1)
    }

    func testCommandRunnerStopsAtTimeout() {
        let start = Date()
        XCTAssertThrowsError(try CommandRunner.run(URL(fileURLWithPath: "/bin/sleep"), arguments: ["30"], input: "",
                                                   path: "/usr/bin:/bin", timeout: 0.5))
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }
}

// MARK: - TranslationError Equatable

extension TranslationError: Equatable {
    public static func == (lhs: TranslationError, rhs: TranslationError) -> Bool {
        switch (lhs, rhs) {
        case (.emptyText, .emptyText):
            return true
        case (.invalidResponse, .invalidResponse):
            return true
        case (.providerDisabled, .providerDisabled):
            return true
        case (.unsupportedLanguage, .unsupportedLanguage):
            return true
        case (.rateLimited, .rateLimited):
            return true
        case (.networkError, .networkError):
            return true
        case (.unknown(let l), .unknown(let r)):
            return l == r
        default:
            return false
        }
    }
}
