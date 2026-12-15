#pragma once

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/xattr.h>
#include <time.h>
#include <unistd.h>

#if defined(__APPLE__)
#include <libproc.h>
#include <sys/param.h>
#include <sys/sysctl.h>
#endif

typedef struct BtrDriveBufferStorage {
	unsigned char *bytes;
	size_t length;
} *BtrDriveBufferHandle;

typedef struct BtrDriveTextStorage {
	char *text;
} *BtrDriveTextHandle;

static inline void btrdriveBufferRelease(BtrDriveBufferHandle handle) {
	if (!handle) { return; }
	free(handle->bytes);
	free(handle);
}

static inline const unsigned char *btrdriveBufferBytes(BtrDriveBufferHandle handle) {
	static const unsigned char empty = 0;
	if (!handle || !handle->bytes) { return &empty; }
	return handle->bytes;
}

static inline int btrdriveBufferLength(BtrDriveBufferHandle handle) {
	return handle && handle->bytes ? (int)handle->length : 0;
}

static inline void btrdriveTextRelease(BtrDriveTextHandle handle) {
	if (!handle) { return; }
	free(handle->text);
	free(handle);
}

static inline const char *btrdriveTextValue(BtrDriveTextHandle handle) {
	return (handle && handle->text) ? handle->text : "";
}

static inline BtrDriveTextHandle btrdriveTextAdopt(char* owned) {
	BtrDriveTextHandle handle = (BtrDriveTextHandle)calloc(1, sizeof(*handle));
	if (!handle) {
		free(owned);
		return NULL;
	}
	handle->text = owned;
	return handle;
}

static inline BtrDriveTextHandle btrdriveTextCopy(const char* src, size_t len) {
	char* copy = (char*)malloc(len + 1u);
	if (!copy) { return NULL; }
	if (len > 0u) { memcpy(copy, src, len); }
	copy[len] = '\0';
	return btrdriveTextAdopt(copy);
}

static inline int btrdriveFsyncFd(int descriptor) {
	if (descriptor < 0) {
		errno = EBADF;
		return -1;
	}
#ifdef F_FULLFSYNC
	if (fcntl(descriptor, F_FULLFSYNC) == 0) { return 0; }
#endif
	return fsync(descriptor);
}

static inline int btrdriveSyncDir(const char* dirPath) {
	if (!dirPath || dirPath[0] == '\0') { return -1; }
	int descriptor = open(dirPath, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
	if (descriptor < 0) { return -1; }
	int result = btrdriveFsyncFd(descriptor);
	close(descriptor);
	return result;
}

static inline long long btrdriveStatSize(int descriptor) {
	struct stat status;
	return fstat(descriptor, &status) == 0 ? (long long)status.st_size : -1LL;
}

static inline long long btrdriveStatBlocks(int descriptor) {
	struct stat status;
	return fstat(descriptor, &status) == 0 ? (long long)status.st_blocks : -1LL;
}

static inline int btrdriveStatLinks(int descriptor) {
	struct stat status;
	return fstat(descriptor, &status) == 0 ? (int)status.st_nlink : 0;
}

static inline long long btrdriveStatNumber(int descriptor) {
	struct stat status;
	return fstat(descriptor, &status) == 0 ? (long long)status.st_ino : -1LL;
}

static inline long long btrdriveStatModifiedMs(int descriptor) {
	struct stat status;
	if (fstat(descriptor, &status) != 0) { return -1LL; }
#if defined(__APPLE__)
	return (long long)status.st_mtimespec.tv_sec * 1000LL + (long long)status.st_mtimespec.tv_nsec / 1000000LL;
#else
	return (long long)status.st_mtim.tv_sec * 1000LL + (long long)status.st_mtim.tv_nsec / 1000000LL;
#endif
}

static inline long long btrdriveStatAccessedSec(int descriptor) {
	struct stat status;
	if (fstat(descriptor, &status) != 0) { return -1LL; }
#if defined(__APPLE__)
	return (long long)status.st_atimespec.tv_sec;
#else
	return (long long)status.st_atim.tv_sec;
#endif
}

// Open without following a final symbolic link; `mode` 0 a directory or file
// to look at, 1 a file to read and write, 2 the same, created if missing.
static inline int btrdriveOpen(const char* path, int mode) {
	int flags = O_CLOEXEC | O_NOFOLLOW | (mode == 0 ? O_RDONLY : O_RDWR) | (mode == 2 ? O_CREAT : 0);
	return open(path, flags, 0644);
}

// Open the file a path descriptor names, for real.
static inline int btrdriveReopen(int descriptor, int writeFlag) {
#if defined(__APPLE__)
	char pathBuf[MAXPATHLEN];
	if (fcntl(descriptor, F_GETPATH, pathBuf) != 0) { return -1; }
	return open(pathBuf, (writeFlag ? O_RDWR : O_RDONLY) | O_CLOEXEC);
#else
	char name[40];
	if (snprintf(name, sizeof(name), "/proc/self/fd/%d", descriptor) >= (int)sizeof(name)) { return -1; }
	return open(name, (writeFlag ? O_RDWR : O_RDONLY) | O_CLOEXEC);
#endif
}

// The same, with the flags the caller asked for (append, truncate, write only).
static inline int btrdriveReopenFlags(int descriptor, int flags) {
#if defined(__APPLE__)
	char pathBuf[MAXPATHLEN];
	if (fcntl(descriptor, F_GETPATH, pathBuf) != 0) { return -1; }
	return open(pathBuf, (flags & ~(O_NOFOLLOW | O_CREAT | O_EXCL)) | O_CLOEXEC);
#else
	char name[40];
	if (snprintf(name, sizeof(name), "/proc/self/fd/%d", descriptor) >= (int)sizeof(name)) { return -1; }
	return open(name, (flags & ~(O_NOFOLLOW | O_CREAT | O_EXCL)) | O_CLOEXEC);
#endif
}

static inline void btrdriveCloseDescriptor(int descriptor) {
	if (descriptor >= 0) { close(descriptor); }
}

// Add one line to the end of a file, creating it (0600) and syncing; 0, or -1.
static inline int btrdriveAppend(const char* path, const char* line) {
	int descriptor = open(path, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC, 0600);
	if (descriptor < 0) { return -1; }
	size_t length = strlen(line);
	size_t done = 0u;
	int failed = 0;
	while (done < length) {
		ssize_t wrote = write(descriptor, line + done, length - done);
		if (wrote < 0) {
			if (errno == EINTR) { continue; }
			failed = 1;
			break;
		}
		done += (size_t)wrote;
	}
	if (!failed && btrdriveFsyncFd(descriptor) != 0) { failed = 1; }
	close(descriptor);
	return failed ? -1 : 0;
}

// Read up to `size` bytes at `offset`. Returns NULL (with errno set) on I/O error,
// never masking pread errors as EOF. Genuine EOF returns a valid handle with length < size (or 0).
static inline BtrDriveBufferHandle btrdriveReadAtBytes(int descriptor, int size, long long offset) {
	if (descriptor < 0 || size < 0 || offset < 0LL) {
		errno = descriptor < 0 ? EBADF : EINVAL;
		return NULL;
	}
	BtrDriveBufferHandle handle = (BtrDriveBufferHandle)calloc(1, sizeof(*handle));
	if (!handle) { return NULL; }
	if (size == 0) { return handle; }
	handle->bytes = (unsigned char*)malloc((size_t)size);
	if (!handle->bytes) {
		free(handle);
		return NULL;
	}
	size_t total = 0u;
	while (total < (size_t)size) {
		ssize_t got = pread(descriptor, handle->bytes + total, (size_t)size - total, (off_t)(offset + (long long)total));
		if (got < 0) {
			if (errno == EINTR) { continue; }
			int saved = errno;
			free(handle->bytes);
			free(handle);
			errno = saved;
			return NULL;
		}
		if (got == 0) { break; }
		total += (size_t)got;
	}
	handle->length = total;
	return handle;
}

static inline int btrdriveResize(int descriptor, long size) { return ftruncate(descriptor, (off_t)size); }

// A moment as this machine's clock shows it, to the minute.
static inline BtrDriveTextHandle btrdriveFormatLocalTime(long long seconds) {
	char buf[64];
	buf[0] = '\0';
	time_t moment = (time_t)seconds;
	struct tm parts;
	if (localtime_r(&moment, &parts) != NULL) {
		strftime(buf, sizeof(buf), "%Y-%m-%d %H:%M", &parts);
	}
	return btrdriveTextCopy(buf, strlen(buf));
}

static inline int btrdriveLastErrno(void) {
	return errno;
}

static inline bool btrdriveOpenTruncating(int flags) {
	return (flags & O_TRUNC) != 0;
}

static inline bool btrdriveOpenWriting(int flags) {
	return (flags & O_ACCMODE) != O_RDONLY || (flags & O_TRUNC) != 0;
}

static inline int btrdriveErrnoRofs(void) { return EROFS; }
static inline int btrdriveErrnoBusy(void) { return EBUSY; }
static inline int btrdriveErrnoNxio(void) { return ENXIO; }

// Set the modification time and leave the access time alone.
static inline int btrdriveSetModified(int descriptor, long seconds, long nanoseconds) {
	struct timespec times[2];
	times[0].tv_sec = 0;
	times[0].tv_nsec = UTIME_OMIT;
	times[1].tv_sec = (time_t)seconds;
	times[1].tv_nsec = nanoseconds;
	return futimens(descriptor, times);
}

// Set the access time and leave the modification time alone.
static inline int btrdriveSetAccessed(int descriptor, long seconds) {
	struct timespec times[2];
	times[0].tv_sec = (time_t)seconds;
	times[0].tv_nsec = 0;
	times[1].tv_sec = 0;
	times[1].tv_nsec = UTIME_OMIT;
	return futimens(descriptor, times);
}

// Give back all of a file's blocks and mark it not downloaded, only when nothing else has it open.
static inline int btrdriveEvict(int descriptor) {
	struct stat status;
#if defined(__linux__)
	sigset_t sigioSet;
	sigset_t oldMask;
	sigemptyset(&sigioSet);
	sigaddset(&sigioSet, SIGIO);
	if (pthread_sigmask(SIG_BLOCK, &sigioSet, &oldMask) != 0) { return -1; }
	if (fstat(descriptor, &status) != 0 || fcntl(descriptor, F_SETLEASE, F_WRLCK) != 0) {
		pthread_sigmask(SIG_SETMASK, &oldMask, NULL);
		return -1;
	}
	int result = fsetxattr(descriptor, "user.drive.state", "cloud", 5, 0);
	struct timespec times[2] = { status.st_atim, status.st_mtim };
	if (result == 0) { result = ftruncate(descriptor, 0) != 0 || ftruncate(descriptor, status.st_size) != 0 || futimens(descriptor, times) != 0 ? -1 : 0; }
	fcntl(descriptor, F_SETLEASE, F_UNLCK);
	if (!sigismember(&oldMask, SIGIO)) {
		struct timespec zero = { 0, 0 };
		while (sigtimedwait(&sigioSet, NULL, &zero) >= 0) {}
	}
	pthread_sigmask(SIG_SETMASK, &oldMask, NULL);
	return result;
#elif defined(__APPLE__)
	if (fstat(descriptor, &status) != 0 || flock(descriptor, LOCK_EX | LOCK_NB) != 0) { return -1; }
	int result = fsetxattr(descriptor, "user.drive.state", "cloud", 5, 0, 0);
	struct timespec times[2] = { status.st_atimespec, status.st_mtimespec };
	if (result == 0) { result = ftruncate(descriptor, 0) != 0 || ftruncate(descriptor, status.st_size) != 0 || futimens(descriptor, times) != 0 ? -1 : 0; }
	flock(descriptor, LOCK_UN);
	return result;
#else
	(void)descriptor;
	(void)status;
	errno = ENOTSUP;
	return -1;
#endif
}

// Write everything the filesystem holding `path` has pending to its disk. 0, or -1.
static inline int btrdriveSyncVolume(const char* path) {
	int descriptor = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
	if (descriptor < 0) { return -1; }
#if defined(__linux__)
	int result = syncfs(descriptor);
#else
	int result = btrdriveFsyncFd(descriptor);
#endif
	close(descriptor);
	return result;
}

// Bytes free for an ordinary user on the filesystem holding `path`, or -1.
static inline long btrdriveFreeBytes(const char* path) {
	struct statvfs status;
	if (statvfs(path, &status) != 0) { return -1; }
	return (long)((unsigned long long)status.f_bavail * (unsigned long long)status.f_frsize);
}

// Copy `length` bytes from `sourceOffset` in `source` to `targetOffset` in `target`.
static inline int btrdriveCopyRange(int target, long targetOffset, int source, long sourceOffset, long length) {
	unsigned char buffer[65536];
	long done = 0;
	while (done < length) {
		size_t want = (size_t)(length - done < (long)sizeof(buffer) ? length - done : (long)sizeof(buffer));
		ssize_t got = pread(source, buffer, want, (off_t)(sourceOffset + done));
		if (got < 0) {
			if (errno == EINTR) { continue; }
			return -1;
		}
		if (got == 0) {
			errno = EIO;
			return -1;
		}
		ssize_t written = 0;
		while (written < got) {
			ssize_t put = pwrite(target, buffer + written, (size_t)(got - written), (off_t)(targetOffset + done + written));
			if (put < 0) {
				if (errno == EINTR) { continue; }
				return -1;
			}
			written += put;
		}
		done += got;
	}
	return 0;
}

// Darwin has no procfs. Linux reads these through the standard filesystem API.
static inline BtrDriveTextHandle btrdriveProcessPath(int pid) {
	if (pid <= 0) { return btrdriveTextCopy("", 0u); }
#if defined(__APPLE__)
	char pathBuf[PROC_PIDPATHINFO_MAXSIZE];
	int length = proc_pidpath(pid, pathBuf, (uint32_t)sizeof(pathBuf));
	if (length <= 0) { return btrdriveTextCopy("", 0u); }
	return btrdriveTextCopy(pathBuf, (size_t)length);
#else
	return btrdriveTextCopy("", 0u);
#endif
}

// Process argv bytes separated by NUL bytes (matching `/proc/<pid>/cmdline`).
static inline BtrDriveBufferHandle btrdriveProcessArguments(int pid) {
	if (pid <= 0) { return NULL; }
#if defined(__APPLE__)
	int mib[3] = { CTL_KERN, KERN_PROCARGS2, pid };
	size_t size = 0u;
	if (sysctl(mib, 3, NULL, &size, NULL, 0) != 0 || size < sizeof(int)) { return NULL; }
	size += 256u;
	unsigned char* raw = (unsigned char*)malloc(size);
	if (!raw) { return NULL; }
	if (sysctl(mib, 3, raw, &size, NULL, 0) != 0 || size < sizeof(int)) {
		free(raw);
		return NULL;
	}
	int argc = 0;
	memcpy(&argc, raw, sizeof(int));
	if (argc <= 0 || argc > 4096) {
		free(raw);
		return NULL;
	}
	size_t pos = sizeof(int);
	// Skip exec_path string and trailing NUL padding before argv[0].
	while (pos < size && raw[pos] != '\0') { pos++; }
	while (pos < size && raw[pos] == '\0') { pos++; }
	size_t argStart = pos;
	int found = 0;
	while (pos < size && found < argc) {
		while (pos < size && raw[pos] != '\0') { pos++; }
		if (pos < size) {
			pos++;
			found++;
		}
	}
	size_t argLen = pos > argStart ? (pos - argStart) : 0u;
	BtrDriveBufferHandle handle = (BtrDriveBufferHandle)calloc(1, sizeof(*handle));
	if (!handle) {
		free(raw);
		return NULL;
	}
	if (argLen > 0u) {
		handle->bytes = (unsigned char*)malloc(argLen);
		if (!handle->bytes) {
			free(handle);
			free(raw);
			return NULL;
		}
		memcpy(handle->bytes, raw + argStart, argLen);
		handle->length = argLen;
	}
	free(raw);
	return handle;
#else
	return NULL;
#endif
}

// How many entries a directory has; -1 when it cannot be read.
static inline long long btrdriveCountEntries(const char* path) {
	DIR* directory = opendir(path);
	if (!directory) { return -1; }
	long long count = 0;
	struct dirent* entry;
	while ((entry = readdir(directory)) != NULL) {
		const char* name = entry->d_name;
		if (name[0] == '.' && (name[1] == 0 || (name[1] == '.' && name[2] == 0))) { continue; }
		count++;
	}
	closedir(directory);
	return count;
}

static inline int btrdriveLink(const char* existing, const char* created) { return link(existing, created); }

static inline int btrdriveRemoveDirectory(const char* path) { return rmdir(path); }

static inline int btrdriveSynchronize(int descriptor) { return btrdriveFsyncFd(descriptor); }
