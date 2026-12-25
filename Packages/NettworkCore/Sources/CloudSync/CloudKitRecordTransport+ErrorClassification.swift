#if canImport(CloudKit)
    @preconcurrency import CloudKit
    import Foundation
    import NetworkModel
    import WorkspaceChangeControl

    extension CloudKitRecordTransport {
        /// An atomic modify reports the failing record's own error inside `.partialFailure`; the siblings only say `.batchRequestFailed`.
        /// Deterministic choice among item errors: a conflict first, then a possibly-committed
        /// network error, then any other failure.
        static func primaryError(_ error: Error) -> Error {
            guard let cloudError = error as? CKError, cloudError.code == .partialFailure,
                let itemErrors = cloudError.partialErrorsByItemID?.values.filter({ ($0 as? CKError)?.code != .batchRequestFailed }),
                !itemErrors.isEmpty
            else { return error }
            return itemErrors.first(where: isServerRecordChanged) ?? itemErrors.first(where: isIndeterminateNetworkError)
                ?? itemErrors.min { String(describing: $0) < String(describing: $1) } ?? error
        }

        static func isServerRecordChanged(_ error: Error) -> Bool {
            (error as? CKError)?.code == .serverRecordChanged
        }

        /// The save may have committed before the failure, so the caller must check the receipt before retrying.
        static func isIndeterminateNetworkError(_ error: Error) -> Bool {
            guard let cloudError = error as? CKError else { return false }
            switch cloudError.code {
            case .networkUnavailable, .networkFailure, .serviceUnavailable, .serverResponseLost, .zoneBusy: return true
            default: return false
            }
        }

        static func failure(for error: Error, resourceKeys: Set<ResourceKey>) -> SyncFailure {
            guard let cloudError = error as? CKError else {
                return SyncFailure(category: .unknown, message: CloudFailureClassifier.message(for: error), resourceKeys: resourceKeys)
            }
            return SyncFailure(
                category: category(for: cloudError.code), message: cloudError.localizedDescription,
                retryAfter: cloudError.retryAfterSeconds.map { Date.now.addingTimeInterval($0) }, resourceKeys: resourceKeys)
        }

        private static func category(for code: CKError.Code) -> SyncFailureCategory {
            switch code {
            case .networkUnavailable, .networkFailure, .serviceUnavailable, .serverResponseLost, .zoneBusy, .operationCancelled: .network
            case .requestRateLimited: .rateLimited
            case .quotaExceeded: .quotaExceeded
            case .notAuthenticated, .accountTemporarilyUnavailable: .accountUnavailable
            case .permissionFailure: .permissionDenied
            case .serverRecordChanged: .conflict
            case .limitExceeded: .validation
            default: .unknown
            }
        }
    }
#endif
