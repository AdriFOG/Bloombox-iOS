import Foundation

@main enum PromptTests {
    static func main() {
        let request = UUID(), first = UUID(), next = UUID()
        var window = BloomBoxPromptWindow(request: request)
        precondition(window.observe(request, first, now: 1))
        precondition(window.observe(request, first, now: 118))
        precondition(!window.allows(request, first, now: 121))
        precondition(window.observe(request, next, now: 130))
        precondition(!window.observe(request, first, now: 131))
        precondition(!window.allows(UUID(), next, now: 131))
        window.finish()
        precondition(!window.observe(request, next, now: 132))
        print("Prompt window passed")
    }
}
