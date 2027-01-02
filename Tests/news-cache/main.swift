import Foundation
func check(_ condition: @autoclosure () -> Bool, _ note: String) {
    precondition(condition(), note)
}
check(BloomBoxNewsCachePolicy.isHTTPS(URL(string: "https://example.com/news.gif")!),
      "HTTPS sources are accepted")
check(!BloomBoxNewsCachePolicy.isHTTPS(URL(string: "http://example.com/news.gif")!),
      "HTTP sources are rejected")
check(!BloomBoxNewsCachePolicy.isHTTPS(URL(string: "file:///private/test.gif")!),
      "Local files are not a remote News source")
let fm = FileManager.default
let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
try fm.createDirectory(at: folder, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: folder) }
let oldest = folder.appendingPathComponent("one.gif")
let second = folder.appendingPathComponent("two.gif")
let latest = folder.appendingPathComponent("three.gif")
let unrelated = folder.appendingPathComponent("personal.jpg")
for file in [oldest, second, latest, unrelated] {
    try Data(repeating: 7, count: 10).write(to: file)
}
for (date, url) in zip([Date(timeIntervalSince1970: 100),
                        Date(timeIntervalSince1970: 200),
                        Date(timeIntervalSince1970: 300)], [oldest, second, latest]) {
    try fm.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
}
let count = try BloomBoxNewsCachePolicy.prune(in: folder, keeping: latest, limitBytes: 19)
check(count == 10, "Cache must stay within the byte budget")
check(!fm.fileExists(atPath: oldest.path) && !fm.fileExists(atPath: second.path),
      "Old GIFs should be evicted first")
check(fm.fileExists(atPath: latest.path) && fm.fileExists(atPath: unrelated.path),
      "Pinned news image and unrelated media should survive")
print("BloomBox News GIF cache: HTTPS validation, eviction, pinned asset and unrelated files passed.")

check(BloomBoxNewsCachePolicy.feedLanguage(preferred: "pt-BR", system: "es-MX") == "pt-BR",
      "The explicit Brazilian Portuguese choice overrides the device language")
check(BloomBoxNewsCachePolicy.feedLanguage(preferred: "system", system: "pt_BR") == "pt-BR",
      "System Brazilian Portuguese loads the Brazilian edition")
check(BloomBoxNewsCachePolicy.feedLanguage(preferred: "en", system: "pt-BR") == "en",
      "An explicit English choice still loads the English edition")
check(BloomBoxNewsCachePolicy.feedLanguage(preferred: "es", system: "en-US") == "es",
      "The Spanish edition remains selectable")

let feeds = folder.appendingPathComponent("feeds", isDirectory: true)
let key1 = String(repeating: "a", count: 64)
let key2 = String(repeating: "b", count: 64)
let sample = Data(#"{"posts":[{"id":"notice","title":"Title","text":"Text"}]}"#.utf8)
try BloomBoxNewsCachePolicy.storeFeed(sample, in: feeds, key: key1)
let restored = try BloomBoxNewsCachePolicy.readFeed(in: feeds, key: key1)
let other = try BloomBoxNewsCachePolicy.readFeed(in: feeds, key: key2)
check(restored == sample && other == nil, "Feed data is reusable and isolated by source")
try BloomBoxNewsCachePolicy.storeFeed(Data(repeating: 1, count: BloomBoxNewsCachePolicy.maxFeedBytes + 1), in: feeds, key: key1)
let afterOversize = try BloomBoxNewsCachePolicy.readFeed(in: feeds, key: key1)
check(afterOversize == sample, "An oversize response must not replace a good cache")
try BloomBoxNewsCachePolicy.storeFeed(sample, in: feeds, key: "../not-a-key")
let invalid = try BloomBoxNewsCachePolicy.readFeed(in: feeds, key: "../not-a-key")
check(invalid == nil, "The cache only accepts canonical local names")
for index in 0..<12 {
    let suffix = String(index, radix: 16)
    let key = String(repeating: "0", count: 64 - suffix.count) + suffix
    check(key.utf8.count == 64, "Each test feed has a canonical key")
    try BloomBoxNewsCachePolicy.storeFeed(sample, in: feeds, key: key)
    let justStored = try BloomBoxNewsCachePolicy.readFeed(in: feeds, key: key)
    check(justStored == sample, "Eviction always preserves the newly written feed")
    let files = try fm.contentsOfDirectory(atPath: feeds.path)
    check(files.count == min(index + 2, BloomBoxNewsCachePolicy.maxFeedFiles),
          "Feed eviction preserves the expected number of canonical files")
}
let savedFeeds = try fm.contentsOfDirectory(atPath: feeds.path)
check(savedFeeds.count == BloomBoxNewsCachePolicy.maxFeedFiles, "The feed file count stays bounded")
print("BloomBox News feed cache: reuse, source isolation, size and eviction passed.")
