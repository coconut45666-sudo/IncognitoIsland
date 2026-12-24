// Every key is required in every catalog. The test suite checks parameters too.
enum TextKey: String, CaseIterable {
    case appName, language, all, folders, images
    case pdf, other, folder, file, byDate
    case byName, byType, oneItem, items, add
    case closeLock, enableLock, settings, collapse, locked
    case lockedHint, verifying, unlock, search, clearSearch
    case grid, list, emptyTitle, noMatch, emptyHint
    case tryName, chooseFiles, showAll, dropTitle, dropHint
    case working, release, dragOutside, esc, details
    case dismiss, multi, done, doneHint, multiHint
    case none, selectAll, noneHint, allHint, selection
    case selectionOne, marquee, dropIn, dragOut, restore
    case lockOnClose, noLock, lockSettings, restoreCount, selected
    case selectedOne, board, ok, cancel, exclude
    case undo, finderHint, unlockFirst, serviceTitle, finderName
    case startName, launchInvalid, launchBusy, reopen, statusA11y
    case statusLocked, statusTip, holdA11y, seconds, disableLock
    case lockNow, holdDuration, holdChanged, tapSound, soundOff
    case soundOn, sort, manageFinder, enableFinder, help
    case helpUse, helpSelect, helpStorage, unlockApp, quit
    case open, reveal, allResults, clearAll, addTitle
    case picker, unlockReason, lockScope, lockPrompt, unlockPrompt
    case disableExplain, enableExplain, confirmDisable, confirmEnable, authCancelled
    case authBlocked, authEnroll, authFailed, authUnavailable, authEnabled
    case authDisabled, unchanged, tryAgain, lastAction, journalFailed
    case smaller, limit, restored, restoredOne, excluded
    case excludedOne, partial, unfinished, cannotOpen, timeout
    case more, undoNote, addNote, confirmCount, badSelection
    case checkSelection, stateUnavailable, journalRead, journalInvalid, journalLocation
    case journalCheck, journalFull, journalDir, journalCreate, journalSave
    case journalWrite, journalLock, alreadyBusy, ownData, stateChanged
    case restoreParent, alreadyExcluded, finderRefresh, finderReceive, tagFailure
    case verifyPath, verifyIdentity, regular, noAccess, createFolder
    case openFolder, ownerMismatch, unsafeFolder, originalMissing, unverifiedLink
    case linkConflict, newLinkInvalid, linkUnsupported, invalidTarget, ownerOnly
    case special, invalidLocation, noPackage, noAlias, collision
    case changed, swapChanged, swapFailed, verifySwap, pathMismatch
    case missingSafe, cannotWrite, occupied, restoreFailed, checkRestored
    case restoreMismatch
}
