import Foundation

enum AppError: LocalizedError {
    case noClient
    case notSignedIn
    case signIn(String)
    case http(Int, String)
    case badResponse
    case folderMissing(String)

    var errorDescription: String? {
        switch self {
        case .noClient: return "Google OAuth client is not set."
        case .notSignedIn: return "Not signed in to Google."
        case .signIn(let msg): return "Sign-in failed: \(msg)"
        case .http(let code, let msg): return "Google Drive error \(code): \(msg)"
        case .badResponse: return "Unexpected response from Google."
        case .folderMissing(let path): return "Folder not found: \(path)"
        }
    }
}

/// True when the error belongs to one item only, so the sync can skip it and go on.
/// Network and auth errors are not item-level: they stop the whole run.
func isItemLevel(_ error: Error) -> Bool {
    if case AppError.http(let code, _) = error { return code >= 400 && code < 500 && code != 401 && code != 429 }
    if let e = error as? URLError {
        return [.fileDoesNotExist, .noPermissionsToReadFile, .fileIsDirectory].contains(e.code)
    }
    return error is CocoaError
}
