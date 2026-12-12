import Foundation
import CryptoKit
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

// These identities also invalidate the QA writer's read-back cache after external changes.
struct VersionStoreFileInfo {
    let state: BackupFileState
    let isRegular: Bool
}

final class VersionStoreDirectory {
    private let descriptor: Int32
    private let parent: VersionStoreDirectory?
    private let name: String
    private let identity: BackupFileState

    init(destination: URL) throws {
        guard destination.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        parent = nil
        name = destination.path
        descriptor = try Self.openDirectory(name, under: AT_FDCWD)
        do { identity = try Self.state(of: descriptor) }
        catch { close(descriptor); throw error }
    }

    init(name: String, under parent: VersionStoreDirectory, create: Bool) throws {
        self.parent = parent
        self.name = name
        if create, mkdirat(parent.descriptor, name, mode_t(0o700)) != 0, errno != EEXIST {
            throw Self.failure()
        }
        descriptor = try Self.openDirectory(name, under: parent.descriptor)
        do {
            identity = try Self.state(of: descriptor)
            if create { try parent.sync() }
        } catch { close(descriptor); throw error }
    }

    deinit { close(descriptor) }

    func locked<T>(create: Bool, _ operation: () throws -> T) throws -> T {
        let flags = O_RDWR | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW
        let lock = openat(descriptor, ".lock", create ? flags | O_CREAT : flags, mode_t(0o600))
        guard lock >= 0 else { throw Self.failure() }
        defer { close(lock) }
        var status = stat()
        guard fstat(lock, &status) == 0, status.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else {
            throw VersionStoreError.changedFile
        }
        while flock(lock, LOCK_EX) != 0 {
            guard errno == EINTR else { throw Self.failure() }
        }
        try verifyLocation()
        let current = try info(".lock")
        guard current?.state.inode == UInt64(status.st_ino),
              current?.state.device == UInt64(bitPattern: Int64(status.st_dev)) else {
            throw VersionStoreError.changedFile
        }
        return try operation()
    }

    func info(_ name: String) throws -> VersionStoreFileInfo? {
        var status = stat()
        if fstatat(descriptor, name, &status, AT_SYMLINK_NOFOLLOW) != 0 {
            if errno == ENOENT { return nil }
            throw Self.failure()
        }
        return VersionStoreFileInfo(state: BackupFileState(status),
                                    isRegular: status.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG))
    }

    func names(limit: Int) throws -> [String] {
        let fd = try Self.openDirectory(".", under: descriptor)
        guard let directory = fdopendir(fd) else {
            let error = Self.failure()
            close(fd)
            throw error
        }
        defer { closedir(directory) }
        var result: [String] = []
        while true {
            errno = 0
            guard let entry = readdir(directory) else {
                if errno != 0 { throw Self.failure() }
                return result
            }
            let capacity = MemoryLayout.size(ofValue: entry.pointee.d_name)
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: capacity) {
                    String(validatingUTF8: $0) ?? ""
                }
            }
            guard name != ".", name != ".." else { continue }
            guard result.count < limit else { throw VersionStoreError.inspectionLimit }
            result.append(name)
        }
    }

    func read(_ name: String, state: BackupFileState, maximumBytes: Int) throws -> Data {
        guard state.size >= 0, state.size <= maximumBytes else { throw LibraryError.tooLarge }
        let fd = openat(descriptor, name, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW)
        guard fd >= 0 else { throw Self.failure() }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var status = stat()
        guard fstat(fd, &status) == 0, status.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
              BackupFileState(status) == state else { throw VersionStoreError.changedFile }
        var bytes = Data()
        while let chunk = try handle.read(upToCount: min(256 * 1024, Int(state.size) - bytes.count + 1)),
              !chunk.isEmpty {
            guard bytes.count + chunk.count <= state.size else { throw VersionStoreError.changedFile }
            bytes.append(chunk)
        }
        guard bytes.count == state.size, try Self.state(of: fd) == state, try info(name)?.state == state else {
            throw VersionStoreError.changedFile
        }
        return bytes
    }

    func publish(_ bytes: Data, as name: String) throws {
        let temporary = ".writing-\(UUID())"
        let fd = openat(descriptor, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
        guard fd >= 0 else { throw Self.failure() }
        defer { unlinkat(descriptor, temporary, 0) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        try handle.write(contentsOf: bytes)
        try handle.synchronize()
        try verifyLocation()
        #if canImport(Darwin)
        guard renameatx_np(descriptor, temporary, descriptor, name, UInt32(RENAME_EXCL)) == 0 else {
            throw Self.failure()
        }
        #else
        guard linkat(descriptor, temporary, descriptor, name, 0) == 0 else { throw Self.failure() }
        #endif
    }

    func remove(_ name: String, state: BackupFileState) throws {
        try verifyLocation()
        guard try info(name)?.state == state else { throw VersionStoreError.changedFile }
        guard unlinkat(descriptor, name, 0) == 0 else { throw Self.failure() }
    }

    func sync() throws {
        while fsync(descriptor) != 0 {
            guard errno == EINTR else { throw Self.failure() }
        }
    }

    func verifyLocation() throws {
        try parent?.verifyLocation()
        var status = stat()
        guard fstatat(parent?.descriptor ?? AT_FDCWD, name, &status, AT_SYMLINK_NOFOLLOW) == 0,
              status.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR) else { throw VersionStoreError.changedFile }
        let observed = BackupFileState(status)
        guard observed.inode == identity.inode, observed.device == identity.device else {
            throw VersionStoreError.changedFile
        }
    }

    private static func openDirectory(_ name: String, under parent: Int32) throws -> Int32 {
        let fd = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw failure() }
        return fd
    }

    private static func state(of descriptor: Int32) throws -> BackupFileState {
        var status = stat()
        guard fstat(descriptor, &status) == 0 else { throw failure() }
        return BackupFileState(status)
    }

    private static func failure() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}

enum VersionStoreHash {
    static func digest(_ bytes: Data) -> String {
        let digits = Array("0123456789abcdef".utf8)
        return String(decoding: SHA256.hash(data: bytes).flatMap { [digits[Int($0 >> 4)], digits[Int($0 & 15)]] },
                      as: UTF8.self)
    }

    static func isDigest(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}
