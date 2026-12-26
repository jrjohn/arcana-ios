//
//  AppError.swift
//  arcana-ios
//
//  Created by John on 2025/11/15.
//

import Foundation
import Alamofire

/// Application-level error types with associated error codes
enum AppError: Error {
    case networkError(ErrorCode, message: String, isRetryable: Bool, underlyingError: Error?)
    case validationError(ErrorCode, field: String, message: String)
    case serverError(ErrorCode, statusCode: Int, message: String)
    case authError(ErrorCode, message: String)
    case conflictError(ErrorCode, message: String)
    case databaseError(ErrorCode, message: String, underlyingError: Error?)
    case unknownError(ErrorCode, message: String, underlyingError: Error?)
    
    /// The error code associated with this error
    var errorCode: ErrorCode {
        switch self {
        case .networkError(let code, _, _, _):
            return code
        case .validationError(let code, _, _):
            return code
        case .serverError(let code, _, _):
            return code
        case .authError(let code, _):
            return code
        case .conflictError(let code, _):
            return code
        case .databaseError(let code, _, _):
            return code
        case .unknownError(let code, _, _):
            return code
        }
    }
    
    /// Localized text for the UI. Validation errors carry a field-level text of their own
    /// (`UserValidator.ValidationError.userMessage`).
    var userMessage: String {
        errorCode.localizationKey.localized
    }

    /// English diagnostic message for logs and analytics; may hold a raw server response.
    /// The UI shows `userMessage` instead.
    var message: String {
        switch self {
        case .networkError(_, let message, _, _),
             .validationError(_, _, let message),
             .serverError(_, _, let message),
             .authError(_, let message),
             .conflictError(_, let message),
             .databaseError(_, let message, _),
             .unknownError(_, let message, _):
            return message
        }
    }
    
    /// Whether the operation can be retried
    var isRetryable: Bool {
        switch self {
        case .networkError(_, _, let retryable, _):
            return retryable
        case .serverError(let code, _, _):
            return code.isRetryable
        case .conflictError:
            return true
        case .validationError, .authError, .databaseError, .unknownError:
            return false
        }
    }
    
    /// HTTP status of the server's answer, if there was one
    var statusCode: Int? {
        switch self {
        case .serverError(_, let statusCode, _):
            return statusCode
        case .authError(.E4001_UNAUTHORIZED, _):
            return 401
        case .authError(.E4002_FORBIDDEN, _):
            return 403
        case .conflictError:
            return 409
        default:
            return nil
        }
    }

    /// Whether the same request can succeed later without a change: there was no answer
    /// (whatever the reason), or the server is overloaded or broken. Everything else is a refusal.
    var isTemporary: Bool {
        if case .networkError = self { return true }
        guard let statusCode else { return false }
        return statusCode >= 500 || [408, 425, 429].contains(statusCode)
    }

    /// The underlying system error if available
    var underlyingError: Error? {
        switch self {
        case .networkError(_, _, _, let error),
             .databaseError(_, _, let error),
             .unknownError(_, _, let error):
            return error
        default:
            return nil
        }
    }
    
    /// Convert any error to an AppError
    static func from(_ error: Error) -> AppError {
        // Already an AppError
        if let appError = error as? AppError {
            return appError
        }
        
        // Alamofire wraps both the HTTP status and the URLError / DecodingError
        if let afError = error as? AFError {
            return from(afError)
        }

        if error is CancellationError {
            return from(URLError(.cancelled))
        }

        // URLError (network errors)
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost:
                return .networkError(
                    .E1000_NO_CONNECTION,
                    message: "No internet connection available",
                    isRetryable: true,
                    underlyingError: urlError
                )
            case .timedOut:
                return .networkError(
                    .E1001_CONNECTION_TIMEOUT,
                    message: "Connection attempt timed out",
                    isRetryable: true,
                    underlyingError: urlError
                )
            case .cannotFindHost, .dnsLookupFailed:
                return .networkError(
                    .E1002_UNKNOWN_HOST,
                    message: "Unable to resolve host address",
                    isRetryable: true,
                    underlyingError: urlError
                )
            case .cancelled:
                return .networkError(
                    .E1006_REQUEST_CANCELLED,
                    message: "Request was cancelled",
                    isRetryable: false,
                    underlyingError: urlError
                )
            case .secureConnectionFailed, .serverCertificateHasBadDate,
                 .serverCertificateUntrusted, .serverCertificateHasUnknownRoot:
                return .networkError(
                    .E1004_SSL_ERROR,
                    message: "Secure connection failed",
                    isRetryable: false,
                    underlyingError: urlError
                )
            default:
                return .networkError(
                    .E1003_NETWORK_IO,
                    message: "Network error occurred",
                    isRetryable: true,
                    underlyingError: urlError
                )
            }
        }
        
        // DecodingError (JSON parsing)
        if let decodingError = error as? DecodingError {
            return .unknownError(
                .E9004_DESERIALIZATION_ERROR,
                message: "Failed to parse server response",
                underlyingError: decodingError
            )
        }
        
        // EncodingError
        if let encodingError = error as? EncodingError {
            return .unknownError(
                .E9003_SERIALIZATION_ERROR,
                message: "Failed to encode data",
                underlyingError: encodingError
            )
        }
        
        // Generic error
        return .unknownError(
            .E9000_UNKNOWN,
            message: error.localizedDescription,
            underlyingError: error
        )
    }
    
    private static func from(_ afError: AFError) -> AppError {
        if case .responseValidationFailed(.unacceptableStatusCode(let statusCode)) = afError {
            return fromHTTPResponse(statusCode: statusCode, data: Data("HTTP \(statusCode)".utf8))
        }
        if case .explicitlyCancelled = afError {
            return from(URLError(.cancelled))
        }
        if let underlyingError = afError.underlyingError {
            return from(underlyingError)
        }
        if case .responseSerializationFailed = afError {
            return .unknownError(
                .E9004_DESERIALIZATION_ERROR,
                message: "Failed to parse server response",
                underlyingError: afError
            )
        }
        return .unknownError(.E9000_UNKNOWN, message: afError.localizedDescription, underlyingError: afError)
    }

    /// Create an AppError from HTTP response
    static func fromHTTPResponse(statusCode: Int, data: Data?) -> AppError {
        let message = data.flatMap { String(data: $0, encoding: .utf8) } ?? "Unknown error"
        
        switch statusCode {
        case 400:
            return .serverError(.E3001_BAD_REQUEST, statusCode: statusCode, message: message)
        case 401:
            return .authError(.E4001_UNAUTHORIZED, message: message)
        case 403:
            return .authError(.E4002_FORBIDDEN, message: message)
        case 404:
            return .serverError(.E3002_NOT_FOUND, statusCode: statusCode, message: message)
        case 409:
            return .conflictError(.E5000_DATA_CONFLICT, message: message)
        case 429:
            return .serverError(.E3004_RATE_LIMITED, statusCode: statusCode, message: message)
        case 500...599:
            return .serverError(.E3005_INTERNAL_SERVER_ERROR, statusCode: statusCode, message: message)
        default:
            return .serverError(.E3000_SERVER_ERROR, statusCode: statusCode, message: message)
        }
    }
}

// MARK: - LocalizedError Conformance
extension AppError: LocalizedError {
    var errorDescription: String? {
        return "[\(errorCode.code)] \(userMessage)"
    }
    
    var failureReason: String? {
        return userMessage
    }
    
    var recoverySuggestion: String? {
        // Specific guidance first; the generic retry hint is only a fallback.
        // (Checking isRetryable first made the E1000 case unreachable, since
        // no-connection errors are always retryable.)
        switch self {
        case .networkError(.E1000_NO_CONNECTION, _, _, _):
            return L10n.Recovery.checkConnection.localized
        case .validationError:
            return L10n.Recovery.correctFields.localized
        case .authError(.E4003_SESSION_EXPIRED, _):
            return L10n.Recovery.signInAgain.localized
        default:
            return isRetryable ? L10n.Recovery.tryAgain.localized : nil
        }
    }
}

// MARK: - CustomStringConvertible
extension AppError: CustomStringConvertible {
    var description: String {
        var desc = "[\(errorCode.code)] \(errorCode.category): \(message)"
        
        if let underlying = underlyingError {
            desc += " | Underlying: \(underlying.localizedDescription)"
        }
        
        return desc
    }
}
