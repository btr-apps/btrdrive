#pragma once

// Borrowed for one call. A null path denotes an unavailable, non-local or
// non-directory selection, so a mixed selection can never be partially applied.
typedef struct BtrDriveSelection {
	char *program;
	char **paths;
	int count;
} *BtrDriveMenuSelection;

static inline int btrdriveSelectionCount(BtrDriveMenuSelection items) {
	return items && items->paths ? items->count : 0;
}

static inline char *btrdriveSelectionPath(BtrDriveMenuSelection items, int index) {
	return index >= 0 && index < btrdriveSelectionCount(items) ? items->paths[index] : 0;
}

static inline char *btrdriveSelectionProgram(BtrDriveMenuSelection items) {
	return items ? items->program : 0;
}
