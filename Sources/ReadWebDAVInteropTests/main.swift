import Foundation
import ReadData

enum InteropError: Error, CustomStringConvertible {
    case failed(String)

    var description: String {
        switch self {
        case .failed(let message):
            return message
        }
    }
}

func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() {
        throw InteropError.failed(message)
    }
}

let serverScript = """
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

store = {}
last_modified = "Fri, 03 Jul 2026 10:00:00 GMT"

class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, format, *args):
        return

    def send_body(self, status, body=b"", content_type="application/octet-stream"):
        self.send_response(status)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Content-Type", content_type)
        self.end_headers()
        if body:
            self.wfile.write(body)

    def do_PUT(self):
        length = int(self.headers.get("Content-Length", "0"))
        store[self.path] = self.rfile.read(length)
        self.send_body(201)

    def do_GET(self):
        if self.path not in store:
            self.send_body(404)
            return
        self.send_body(200, store[self.path])

    def do_DELETE(self):
        store.pop(self.path, None)
        self.send_body(204)

    def do_PROPFIND(self):
        prefix = self.path.rstrip("/") + "/"
        responses = []
        for path, data in sorted(store.items()):
            if path.startswith(prefix):
                href = path
                if href.startswith("/root/"):
                    href = href[len("/root/"):]
                responses.append(f\"\"\"
      <d:response>
        <d:href>{href}</d:href>
        <d:propstat><d:prop>
          <d:getcontentlength>{len(data)}</d:getcontentlength>
          <d:getlastmodified>{last_modified}</d:getlastmodified>
        </d:prop></d:propstat>
      </d:response>\"\"\")
        body = (\"\"\"<?xml version="1.0" encoding="utf-8"?>
<d:multistatus xmlns:d="DAV:">\"\"\" + "".join(responses) + \"\"\"
</d:multistatus>\"\"\").encode("utf-8")
        self.send_body(207, body, "application/xml; charset=utf-8")

server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
print(server.server_address[1], flush=True)
server.serve_forever()
"""

func makeServerScript() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("read-webdav-interop-\(UUID().uuidString).py")
    try Data(serverScript.utf8).write(to: url)
    return url
}

func startServer(scriptURL: URL) throws -> (Process, Int) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = ["python3", scriptURL.path]

    let stdout = Pipe()
    let stderr = Pipe()
    process.standardOutput = stdout
    process.standardError = stderr
    try process.run()

    let data = stdout.fileHandleForReading.availableData
    guard
        let text = String(data: data, encoding: .utf8),
        let port = Int(text.trimmingCharacters(in: .whitespacesAndNewlines))
    else {
        let errorText = String(data: stderr.fileHandleForReading.availableData, encoding: .utf8) ?? ""
        process.terminate()
        throw InteropError.failed("Unable to start local WebDAV server \(errorText)")
    }

    return (process, port)
}

do {
    let scriptURL = try makeServerScript()
    defer { try? FileManager.default.removeItem(at: scriptURL) }

    let (server, port) = try startServer(scriptURL: scriptURL)
    defer {
        server.terminate()
        server.waitUntilExit()
    }

    let config = WebDAVConfig(raw: [
        "id": .string("local-interop"),
        "url": .string("http://127.0.0.1:\(port)/root")
    ])
    let client = WebDAVClient(
        config: config,
        transport: WebDAVURLSessionTransport(timeout: 5).send
    )
    let service = WebDAVBackupSyncService(client: client)
    let localData = Data("interop-backup".utf8)
    let local = WebDAVBackupVersion(
        localPath: "backup/latest.zip",
        data: localData,
        modifiedAt: "2026-07-03T10:00:00Z"
    )

    let upload = try service.sync(localData: localData, local: local, remote: nil)
    try expect(upload.uploadedPath == "backup/latest.zip", "Upload path mismatch")

    let resources = try client.propfind(path: "backup")
    try expect(resources.count == 1, "PROPFIND resource count mismatch")
    try expect(resources.first?.href == "backup/latest.zip", "PROPFIND href mismatch")
    try expect(resources.first?.contentLength == localData.count, "PROPFIND content length mismatch")

    let remote = WebDAVBackupVersion(resource: resources[0])
    let download = try service.sync(localData: nil, local: nil, remote: remote)
    try expect(download.downloadedData == localData, "Downloaded data mismatch")

    try client.delete(path: "backup/latest.zip")
    let emptyResources = try client.propfind(path: "backup")
    try expect(emptyResources.isEmpty, "DELETE/PROPFIND cleanup mismatch")

    print("PASS WebDAV localhost interoperability")
} catch {
    fputs("FAIL \(error)\\n", stderr)
    exit(1)
}
