import Foundation

let id = "1abc_DEF-234567890"
let link = URL(string: "https://drive.google.com/file/d/\(id)/view?usp=sharing&resourcekey=0-AbC_1#ignored")!
let share = BBDriveROMSource(link)!
precondition(share.id == id && share.resourceKey == "0-AbC_1")
precondition(share.download.absoluteString == "https://drive.google.com/uc?export=download&id=\(id)&resourcekey=0-AbC_1")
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
