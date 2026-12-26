//
//  NetworkLoggerTests.swift
//  arcana-iosTests
//
//  README: "Network Logging - Configurable request/response logging with JSON formatting".
//  Exercises the real NetworkLogger that ApiService installs as an Alamofire EventMonitor.
//

import Testing
import Foundation
@testable import arcana_ios

@Suite("NetworkLogger - request formatting")
struct NetworkLoggerTests {

    private func request(body: Data?) -> URLRequest {
        var req = URLRequest(url: URL(string: "https://example.test/api/users?page=2")!)
        req.httpMethod = "POST"
        req.setValue("Bearer secret-token", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        return req
    }

    @Test("JSON bodies are pretty-printed")
    func jsonBodyIsPrettyPrinted() {
        let logger = NetworkLogger(configuration: .default)
        let out = logger.formatRequest(request(body: Data(#"{"first_name":"Ada"}"#.utf8)))
        #expect(out.contains("URL: https://example.test/api/users?page=2"))
        #expect(out.contains("Method: POST"))
        #expect(out.contains("\n  \"first_name\" : \"Ada\""))
    }

    @Test("sensitive headers are redacted, others kept")
    func sensitiveHeadersRedacted() {
        let logger = NetworkLogger(configuration: .default)
        let out = logger.formatRequest(request(body: nil))
        #expect(out.contains("Authorization: ***REDACTED***"))
        #expect(!out.contains("secret-token"))
        #expect(out.contains("Content-Type: application/json"))
        #expect(logger.sanitizeHeaderValue(key: "x-api-key", value: "k") == "***REDACTED***")
        #expect(logger.sanitizeHeaderValue(key: "Accept", value: "a") == "a")
    }

    @Test("sensitive response headers are redacted too")
    func sensitiveResponseHeadersRedacted() throws {
        let response = try #require(HTTPURLResponse(
            url: URL(string: "https://example.test")!, statusCode: 200, httpVersion: nil,
            headerFields: ["Set-Cookie": "session=secret", "Content-Type": "application/json"]
        ))
        let out = NetworkLogger(configuration: .default).formatResponseHeaders(response)
        #expect(out.contains("Set-Cookie: ***REDACTED***"))
        #expect(!out.contains("secret"))
        #expect(out.contains("Content-Type: application/json"))
    }

    @Test("headers and body logging are configurable")
    func headersAndBodyConfigurable() {
        let config = NetworkLoggerConfiguration(enabled: true, logHeaders: false, logBody: false, logLevel: .info)
        let out = NetworkLogger(configuration: config).formatRequest(request(body: Data("{}".utf8)))
        #expect(!out.contains("Headers:"))
        #expect(out.contains("Body: None"))
    }

    @Test("production configuration disables logging")
    func productionDisablesLogging() {
        #expect(NetworkLoggerConfiguration.production.enabled == false)
        #expect(NetworkLogLevel.none.shouldLog == false)
    }
}
