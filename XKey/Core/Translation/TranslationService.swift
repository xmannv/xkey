//
//  TranslationService.swift
//  XKey
//
//  Main Translation Service - Manages providers and handles translation requests
//

import Foundation
import Cocoa

// MARK: - Translation Service

class TranslationService {
    
    // MARK: - Singleton
    
    static let shared = TranslationService()
    
    // MARK: - Properties
    
    /// All available providers - lazily initialized to reduce memory footprint
    private(set) lazy var providers: [TranslationProvider] = {
        // Create providers only when first accessed
        let providerList: [TranslationProvider] = [
            GoogleTranslateProvider(),
            TencentTransmartProvider(),
            VolcanoEngineProvider(),
            AgentCLITranslateProvider(),
            LocalModelTranslateProvider()
        ]
        
        // Setup default configs for each provider. Goes through `providerConfigs` so the saved
        // configs load first: loading them later would drop the default of a newly added provider.
        for (index, provider) in providerList.enumerated() {
            if self.providerConfigs[provider.id] == nil {
                self.providerConfigs[provider.id] = TranslationProviderConfig(
                    id: provider.id,
                    isEnabled: provider.isEnabled,
                    priority: index
                )
            }
            log("Registered translation provider: \(provider.name)")
        }
        
        return providerList
    }()
    
    /// Provider configurations storage (for enable/disable state)
    private var _providerConfigs: [String: TranslationProviderConfig] = [:]
    
    /// Provider configurations accessor
    private var providerConfigs: [String: TranslationProviderConfig] {
        get {
            // Ensure configs are loaded
            if !_configsLoaded {
                loadProviderConfigs()
            }
            return _providerConfigs
        }
        set {
            _providerConfigs = newValue
        }
    }
    
    /// Whether configs have been loaded
    private var _configsLoaded = false
    
    /// Callback for logging (optional)
    var logCallback: ((String) -> Void)?
    
    // MARK: - Initialization
    
    private let loadConfigData: () -> Data?
    private let saveConfigData: (Data) -> Void
    
    init(loadConfigData: @escaping () -> Data? = { SharedSettings.shared.getTranslationProviderConfigs() },
         saveConfigData: @escaping (Data) -> Void = { SharedSettings.shared.setTranslationProviderConfigs($0) }) {
        self.loadConfigData = loadConfigData
        self.saveConfigData = saveConfigData
        // Lazy initialization - providers will be created when first accessed
        // This saves ~20-30MB of memory until translation is actually needed
    }
    
    // MARK: - Provider Management
    
    /// Register a new translation provider
    func registerProvider(_ provider: TranslationProvider) {
        // Remove existing provider with same ID
        providers.removeAll { $0.id == provider.id }
        providers.append(provider)
        
        // Create default config if not exists
        if providerConfigs[provider.id] == nil {
            providerConfigs[provider.id] = TranslationProviderConfig(
                id: provider.id,
                isEnabled: provider.isEnabled,
                priority: providers.count - 1
            )
        }
        
        log("Registered translation provider: \(provider.name)")
    }
    
    /// Get all providers sorted by priority
    var sortedProviders: [TranslationProvider] {
        return providers.sorted { provider1, provider2 in
            let priority1 = providerConfigs[provider1.id]?.priority ?? Int.max
            let priority2 = providerConfigs[provider2.id]?.priority ?? Int.max
            return priority1 < priority2
        }
    }
    
    /// Get enabled providers sorted by priority
    var enabledProviders: [TranslationProvider] {
        return sortedProviders.filter { provider in
            return providerConfigs[provider.id]?.isEnabled ?? provider.isEnabled
        }
    }
    
    /// Check if a provider is enabled
    func isProviderEnabled(_ providerId: String) -> Bool {
        return providerConfigs[providerId]?.isEnabled ?? true
    }
    
    /// Enable/disable a provider
    func setProviderEnabled(_ providerId: String, enabled: Bool) {
        _ = providers  // Registers the default configs
        if var config = providerConfigs[providerId] {
            config.isEnabled = enabled
            providerConfigs[providerId] = config
        } else {
            providerConfigs[providerId] = TranslationProviderConfig(id: providerId, isEnabled: enabled)
        }
        saveProviderConfigs()
        log("Provider \(providerId) enabled: \(enabled)")
    }

    /// Set the order providers are tried in
    func setProviderOrder(_ providerIds: [String]) {
        _ = providers  // Registers the default configs
        for (priority, id) in providerIds.enumerated() {
            providerConfigs[id]?.priority = priority
        }
        saveProviderConfigs()
    }
    
    // MARK: - Translation
    
    /// Translate text using the first available enabled provider
    /// - Parameters:
    ///   - text: The text to translate
    ///   - sourceLanguageCode: ISO 639-1 source language code (default: "auto")
    ///   - targetLanguageCode: ISO 639-1 target language code
    func translate(
        text: String,
        from sourceLanguageCode: String = "auto",
        to targetLanguageCode: String
    ) async throws -> TranslationResult {
        
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw TranslationError.emptyText
        }
        
        let enabled = enabledProviders
        guard !enabled.isEmpty else {
            throw TranslationError.providerDisabled
        }
        
        log("Translating '\(text.prefix(50))...' from \(sourceLanguageCode) to \(targetLanguageCode)")
        
        // Try each provider in order until one succeeds
        var lastError: Error?
        for provider in enabled {
            do {
                let result = try await provider.translate(
                    text: text,
                    from: sourceLanguageCode,
                    to: targetLanguageCode
                )
                
                // Validate: provider returned non-empty translation
                if result.translatedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    log("Provider \(provider.name) returned empty translation, trying next provider")
                    lastError = TranslationError.invalidResponse
                    continue
                }
                
                log("Translation successful via \(provider.name): '\(result.translatedText.prefix(50))...'")
                return result
            } catch {
                log("Provider \(provider.name) failed: \(error.localizedDescription)")
                lastError = error
            }
        }
        
        throw lastError ?? TranslationError.unknown("All providers failed")
    }
    
    /// Translate using TranslationLanguage objects (convenience method)
    func translate(
        text: String,
        from sourceLanguage: TranslationLanguage,
        to targetLanguage: TranslationLanguage
    ) async throws -> TranslationResult {
        return try await translate(
            text: text,
            from: sourceLanguage.code,
            to: targetLanguage.code
        )
    }
    
    // MARK: - AX Text Reading
    
    /// Source of the retrieved text
    enum TextSource {
        case selection       // Text was selected by user
        case clipboard       // Text was copied via Cmd+C
        case fullValue       // Entire text field value (no selection)
    }
    
    /// Result of text retrieval including source information
    struct TextRetrievalResult {
        let text: String
        let source: TextSource
        let element: AXUIElement?
        let app = NSWorkspace.shared.frontmostApplication?.processIdentifier
        
        /// Whether to use select-all before paste when replacing
        var needsSelectAllForReplace: Bool {
            return source == .fullValue
        }
    }
    
    /// Read selected text from the focused application using Accessibility API
    /// Falls back to Cmd+C (copy) if AX fails
    func getSelectedText() -> String? {
        return getSelectedTextWithSource()?.text
    }
    
    /// Read selected text with source information
    /// Returns both the text and how it was retrieved
    func getSelectedTextWithSource() -> TextRetrievalResult? {
        guard let axElement = AXHelper.getFocusedElement() else {
            log("Cannot get focused element, trying clipboard fallback")
            if let text = getTextViaClipboard() {
                return TextRetrievalResult(text: text, source: .clipboard, element: nil)
            }
            return nil
        }
        
        // First, try to get selected text directly via AX
        if let selectedText = AXHelper.getString(axElement, attribute: kAXSelectedTextAttribute),
           !selectedText.isEmpty {
            log("Got selected text via AX: '\(selectedText.prefix(50))...'")
            return TextRetrievalResult(text: selectedText, source: .selection, element: axElement)
        }
        
        // If no selection via AX, try clipboard fallback (Cmd+C)
        log("No AX selection, trying clipboard fallback")
        if let text = getTextViaClipboard() {
            return TextRetrievalResult(text: text, source: .clipboard, element: axElement)
        }
        
        // Last resort: get entire value (for text fields/areas)
        if let fullText = AXHelper.getString(axElement, attribute: kAXValueAttribute),
           !fullText.isEmpty {
            log("Got full text value: '\(fullText.prefix(50))...'")
            return TextRetrievalResult(text: fullText, source: .fullValue, element: axElement)
        }
        
        log("No text found in focused element")
        return nil
    }
    
    /// Whether the text is still where it was read from. A translation can take many seconds, and
    /// replacing after the user moved on would overwrite something else.
    func isStillInPlace(_ original: TextRetrievalResult) -> Bool {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == original.app else { return false }
        let element = AXHelper.getFocusedElement()
        switch original.source {
        case .selection:
            return element.flatMap { AXHelper.getString($0, attribute: kAXSelectedTextAttribute) } == original.text
        case .fullValue:
            return element.flatMap { AXHelper.getString($0, attribute: kAXValueAttribute) } == original.text
        case .clipboard:
            // This app does not expose its selection, so only the focused element can be compared.
            return element == original.element
        }
    }
    
    /// Get text by simulating Cmd+C and reading clipboard
    private func getTextViaClipboard() -> String? {
        let pasteboard = NSPasteboard.general
        
        // Get frontmost app PID
        guard let frontmostApp = NSWorkspace.shared.frontmostApplication else {
            log("Clipboard fallback: no frontmost app")
            return nil
        }
        let pid = frontmostApp.processIdentifier
        log("Clipboard fallback: targeting \(frontmostApp.bundleIdentifier ?? "Unknown") (PID: \(pid))")
        
        // Save current clipboard
        let oldContent = pasteboard.string(forType: .string)
        log("Clipboard fallback: saved old content (\(oldContent?.count ?? 0) chars)")
        
        // Clear clipboard
        pasteboard.clearContents()
        
        // Simulate Cmd+C - use combinedSessionState for better compatibility
        let source = CGEventSource(stateID: .combinedSessionState)
        
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(VietnameseData.KEY_C), keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(VietnameseData.KEY_C), keyDown: false) else {
            log("Clipboard fallback: failed to create CGEvent")
            return nil
        }
        
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        
        // Post directly to the frontmost app's PID
        keyDown.postToPid(pid)
        keyUp.postToPid(pid)
        
        log("Clipboard fallback: Cmd+C posted to PID \(pid), waiting...")
        
        // Wait for clipboard to update (longer for slower apps)
        Thread.sleep(forTimeInterval: 0.2)
        
        // Get text from clipboard
        let copiedText = pasteboard.string(forType: .string)
        log("Clipboard fallback: got '\(copiedText?.prefix(30) ?? "nil")' (\(copiedText?.count ?? 0) chars)")
        
        // Restore old clipboard
        if let old = oldContent {
            pasteboard.clearContents()
            pasteboard.setString(old, forType: .string)
            log("Clipboard fallback: restored old content")
        }
        
        if let text = copiedText, !text.isEmpty {
            log("Got text via clipboard copy: '\(text.prefix(50))...'")
            return text
        }
        
        log("Clipboard fallback: no text copied (nothing selected?)")
        return nil
    }
    
    // MARK: - Case Preservation
    
    /// Preserve the case pattern from original text to translated text
    func preserveCase(original: String, translated: String) -> String {
        guard !original.isEmpty && !translated.isEmpty else {
            return translated
        }
        
        // Detect case pattern of original text
        let isAllUppercase = original == original.uppercased() && original != original.lowercased()
        let isAllLowercase = original == original.lowercased() && original != original.uppercased()
        let isCapitalized = original.first?.isUppercase == true && 
                           original.dropFirst().lowercased() == String(original.dropFirst())
        
        if isAllUppercase {
            // "ĐƯỢC" -> "OKAY"
            return translated.uppercased()
        } else if isAllLowercase {
            // "được" -> "okay"
            return translated.lowercased()
        } else if isCapitalized {
            // "Được" -> "Okay"
            return translated.prefix(1).uppercased() + translated.dropFirst().lowercased()
        } else {
            // Mixed case - keep as-is from translation
            return translated
        }
    }
    
    /// Replace selected text with translated text
    /// Uses clipboard + Cmd+V for maximum compatibility across all apps
    /// Note: AX methods return success but don't actually work for Chrome/Electron DOM-based inputs
    /// - Parameters:
    ///   - newText: The text to replace with
    ///   - selectAllBeforePaste: If true, performs Cmd+A before paste (for full text replacement)
    func replaceSelectedText(with newText: String, selectAllBeforePaste: Bool = false) -> Bool {
        guard let axElement = AXHelper.getFocusedElement() else {
            log("Cannot get focused element for replacement")
            return false
        }
        
        // Get role and app info for debugging
        let role = AXHelper.getString(axElement, attribute: kAXRoleAttribute) ?? "Unknown"
        
        // Get frontmost app bundle ID
        let bundleId = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "Unknown"
        log("Replacing text in \(bundleId), role: \(role), selectAll: \(selectAllBeforePaste)")
        
        // Check if there's a selection
        var hasSelection = false
        if let range = AXHelper.getRange(axElement, attribute: kAXSelectedTextRangeAttribute) {
            hasSelection = range.length > 0
            log("Selection range: location=\(range.location), length=\(range.length)")
        }
        
        // If selectAllBeforePaste is requested, skip AX method and go straight to clipboard
        if selectAllBeforePaste {
            log("Using select all + clipboard paste method")
            return replaceViaClipboardPaste(newText, selectAllFirst: true)
        }
        
        // UNIVERSAL APPROACH: Try AX first, then verify, then fallback
        if hasSelection {
            // Try AX method
            let result = AXHelper.setValue(axElement, attribute: kAXSelectedTextAttribute, value: newText as CFTypeRef)
            log("AX set selected text: \(result == .success ? "reported success" : "failed (\(result.rawValue))")")
            
            if result == .success {
                // VERIFY: Check if the text actually changed
                // Some apps (Chrome, Electron) report success but don't apply the change
                Thread.sleep(forTimeInterval: 0.05) // Small delay to let the change propagate
                
                if let verifyText = AXHelper.getString(axElement, attribute: kAXSelectedTextAttribute) {
                    
                    // Check if selected text now matches what we set
                    // Note: After replacement, selection might be empty or contain the new text
                    if verifyText == newText || verifyText.isEmpty {
                        log("AX replacement VERIFIED - text changed")
                        return true
                    } else {
                        log("AX replacement NOT verified - text unchanged ('\(verifyText.prefix(20))...' != '\(newText.prefix(20))...')")
                        log("Falling back to clipboard + paste")
                    }
                } else {
                    // Can't verify - assume success if result was .success and we can't read selected text anymore
                    // This happens when selection is cleared after replacement
                    log("AX replacement - cannot verify (selection cleared), assuming success")
                    return true
                }
            }
        }
        
        // Fallback: Use clipboard + paste (most reliable)
        log("Using clipboard + paste method")
        return replaceViaClipboardPaste(newText, selectAllFirst: false)
    }
    
    /// Replace text using clipboard and Cmd+V paste
    /// - Parameters:
    ///   - text: The text to paste
    ///   - selectAllFirst: If true, performs Cmd+A before paste to select all text
    private func replaceViaClipboardPaste(_ text: String, selectAllFirst: Bool) -> Bool {
        // Get frontmost app PID
        guard let frontmostApp = NSWorkspace.shared.frontmostApplication else {
            log("Paste fallback: no frontmost app")
            return false
        }
        let pid = frontmostApp.processIdentifier
        
        // Save current clipboard content
        let pasteboard = NSPasteboard.general
        let oldContent = pasteboard.string(forType: .string)
        
        // Set new text to clipboard
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        
        // Use combinedSessionState for better compatibility
        let source = CGEventSource(stateID: .combinedSessionState)
        
        // If selectAllFirst is true, perform Cmd+A first
        if selectAllFirst {
            guard let selectAllDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(VietnameseData.KEY_A), keyDown: true),
                  let selectAllUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(VietnameseData.KEY_A), keyDown: false) else {
                log("Failed to create Cmd+A event")
                return false
            }
            
            selectAllDown.flags = .maskCommand
            selectAllUp.flags = .maskCommand
            
            selectAllDown.postToPid(pid)
            selectAllUp.postToPid(pid)
            
            log("Cmd+A (select all) posted to PID \(pid)")
            
            // Small delay to let select all complete
            Thread.sleep(forTimeInterval: 0.05)
        }
        
        // Key down V with Command
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(VietnameseData.KEY_V), keyDown: true) else {
            log("Failed to create keyDown event")
            return false
        }
        keyDown.flags = .maskCommand
        
        // Key up V with Command
        guard let keyUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(VietnameseData.KEY_V), keyDown: false) else {
            log("Failed to create keyUp event")
            return false
        }
        keyUp.flags = .maskCommand
        
        // Post events directly to the frontmost app's PID
        keyDown.postToPid(pid)
        keyUp.postToPid(pid)
        
        log("Clipboard paste executed to PID \(pid)")
        
        // Optionally restore old clipboard after a delay
        if let old = oldContent {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                pasteboard.clearContents()
                pasteboard.setString(old, forType: .string)
            }
        }
        
        return true
    }
    
    // MARK: - Persistence
    
    private func loadProviderConfigs() {
        guard !_configsLoaded else { return }
        _configsLoaded = true
        
        if let data = loadConfigData(),
           let configs = try? JSONDecoder().decode([TranslationProviderConfig].self, from: data) {
            _providerConfigs = Dictionary(uniqueKeysWithValues: configs.map { ($0.id, $0) })
            log("Loaded \(configs.count) provider configs")
        }
    }
    
    private func saveProviderConfigs() {
        let configs = Array(_providerConfigs.values)
        if let data = try? JSONEncoder().encode(configs) {
            saveConfigData(data)
        }
    }
    
    // MARK: - Logging
    
    private func log(_ message: String) {
        logCallback?("[Translation] \(message)")
    }
}
