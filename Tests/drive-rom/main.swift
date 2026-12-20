import Foundation

let id = "1abc_DEF-234567890"
let link = URL(string: "https://drive.google.com/file/d/\(id)/view?usp=sharing&resourcekey=0-AbC_1#ignored")!
let share = BBDriveROMSource(link)!
precondition(share.id == id && share.resourceKey == "0-AbC_1")
let direct = "https://drive.usercontent.google.com/download?id=\(id)&export=download&confirm=t"
precondition(share.download.absoluteString == direct + "&resourcekey=0-AbC_1")
let cases: [(String, String)] = [
    ("https://drive.google.com/file/d/\(id)/view", direct),
    ("https://drive.google.com/file/d/\(id)/view?pli=1&usp=sharing", direct),
    ("https://docs.google.com/open?id=\(id)&usp=sharing", direct),
    ("https://drive.google.com/uc?id=\(id)&resourcekey=0-AbC_1", direct + "&resourcekey=0-AbC_1"),
    ("https://drive.google.com/drive/folders/\(id)", "https://drive.google.com/drive/folders/\(id)"),
    (direct, direct),
    ("https://drive.google.com/open?usp=sharing", "https://drive.google.com/open?usp=sharing"),
    ("https://drive.google.com.example.com/open?id=\(id)", "https://drive.google.com.example.com/open?id=\(id)"),
    ("https://drive.google.com/file/d/\(id)/view?resourcekey=0-AbC_1", direct + "&resourcekey=0-AbC_1")
]
for (input, expected) in cases {
    let resolved = resolveDriveURL(URL(string: input)!)
    precondition(resolved.absoluteString == expected)
    precondition(resolveDriveURL(resolved) == resolved)
}
precondition(BBDriveROMSource.browserPage(for: link) == link)
precondition(BBDriveROMSource.browserPage(for: URL(string: share.download.absoluteString)!).absoluteString ==
             "https://drive.google.com/file/d/\(id)/view?resourcekey=0-AbC_1")
for path in ["https://drive.google.com/open?id=\(id)", "https://drive.google.com/uc?id=\(id)&export=download",
             "https://drive.usercontent.google.com/download?id=\(id)"] {
    precondition(BBDriveROMSource(URL(string: path)!)?.id == id)
}
for path in ["http://drive.google.com/open?id=\(id)", "https://drive.google.com:444/open?id=\(id)",
             "https://drive.google.com.fake.com/open?id=\(id)", "https://drive.google.com/drive/folders/\(id)",
             "https://drive.google.com/open?id=\(id)&id=\(id)", "https://drive.google.com/file/d/%2F\(id)/view",
             "https://docs.google.com/document/d/\(id)/edit"] {
    precondition(BBDriveROMSource(URL(string: path)!) == nil)
}
precondition(share.permitsHop(to: URL(string: "https://drive.usercontent.google.com/download?id=\(id)&export=download")!))
for path in ["https://accounts.google.com/open?id=\(id)", "https://drive.usercontent.google.com/download?id=anotherF123",
             "https://drive.usercontent.google.com/download?id=\(id)&resourcekey=aDifferentKey",
             "https://drive.usercontent.google.com/download?id=\(id)#page",
             "https://drive.google.com/file/d/\(id)/view"] {
    precondition(!share.permitsHop(to: URL(string: path)!))
}
precondition(BBDriveROMSource.attachmentName("attachment; filename=\"Yume Nikki.zip\"") == "Yume Nikki.zip")
precondition(BBDriveROMSource.attachmentName("Attachment; filename=\"Spanish.zip\"; filename*=UTF-8''Espa%C3%B1ol.zip") == "Español.zip")
for header in ["inline; filename=Danger.zip", "attachment; filename=\"../Outside.zip\"",
               "attachment; filename*=UTF-8''%2Ftmp%2FGame.zip", "attachment; filename=\"a.zip\"; filename=\"b.zip\"",
               "attachment; filename*=UTF-8''game%00.zip"] {
    precondition(BBDriveROMSource.attachmentName(header) == nil)
}
print("Drive ROM: public file shares, resource keys, restricted destinations and attachment names OK.")

// Exercise both Drive kinds with headers resembling actual Google responses.
for kind: BBPublicFetch.Kind in [.driveROM, .driveApp] {
    for (status, mime) in [(200, "text/html"), (200, "application/xhtml+xml"), (404, "text/plain"), (429, "text/plain")] {
        var reader = BBPublicFetch.Reader(kind: kind)
        let reply = "HTTP/1.1 \(status) Test\r\nContent-Type: \(mime)\r\nContent-Length: 4\r\n\r\nOops"
        do {
            _ = try reader.consume(Data(reply.utf8), write: { _ in fatalError("Wrote an error page") })
            fatalError("Unexpectedly accepted Drive error page")
        } catch BBPublicFetch.Failure.drivePage {
        } catch {
            fatalError("Expected a Drive error, got \(error)")
        }
    }
    var reader = BBPublicFetch.Reader(kind: kind)
    let reply = "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Disposition: attachment; filename=\"Juego.zip\"\r\nContent-Length: 4\r\n\r\nTest"
    var written = Data()
    _ = try reader.consume(Data(reply.utf8), write: { written.append($0) })
    precondition(reader.done && reader.expected == 4 && reader.written == 4)
    precondition(written == Data("Test".utf8))
    precondition(BBDriveROMSource.attachmentName(reader.contentDisposition) == "Juego.zip")
}
print("Drive transfer: refuses HTML and missing/quota responses; retains valid attachment name and length.")
