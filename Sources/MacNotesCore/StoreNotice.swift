/// Something the user should know about their files.
public enum StoreNotice: Equatable, Sendable {
    /// library.json could not be read: colours and positions were reset, texts are intact.
    case libraryReset
    /// Some values in library.json could not be read and were reset. The others, and all texts, are intact.
    case libraryDamaged
    /// A file in the notes folder that is not readable UTF-8 text, or too large. It is left as it is.
    case unreadableFile(String)
    /// So many files in the notes folder were left out, because there are too many or they are too large together.
    case tooManyFiles(Int)
    case saveFailed(noteID: String, message: String)
    case librarySaveFailed(message: String)
    case deleteFailed(noteID: String, message: String)
    /// The library lists notes, but the folder with their texts is gone, for example because it was moved.
    case notesFolderMissing
}
