import Foundation

struct UploadReceipt: Codable, Sendable {
  let athlete: Int64
  let job: Int64
  var activity: Int64?
  var failed = false
}

struct StravaUpload: Sendable {
  let access: String
  let send: SendRequest

  private func request(_ path: String) throws -> URLRequest {
    guard (1...4096).contains(access.utf8.count),
      access.utf8.allSatisfy({ (33...126).contains($0) })
    else { throw SyncIssue.credentials }
    guard let url = URL(string: "https://www.strava.com/api/v3/" + path) else {
      throw SyncIssue.badURL
    }
    var req = URLRequest(url: url)
    req.setValue("Bearer " + access, forHTTPHeaderField: "Authorization")
    req.setValue("application/json", forHTTPHeaderField: "Accept")
    return req
  }
  func athlete() async throws -> Int64 {
    struct Account: Decodable { let id: Int64 }
    let result = try await send(request("athlete"), 512_000)
    try result.check()
    guard let account = try? JSONDecoder().decode(Account.self, from: result.data), account.id > 0
    else { throw SyncIssue.badData }
    return account.id
  }
  private func response(_ req: URLRequest, athlete: Int64) async throws -> UploadReceipt {
    struct Status: Decodable {
      let id: Int64
      let activity_id: Int64?
      let error: String?
    }
    let result = try await send(req, 128_000)
    if result.code == 400 || result.code == 422 { throw SyncIssue.refused }
    try result.check()
    guard let item = try? JSONDecoder().decode(Status.self, from: result.data), item.id > 0 else {
      throw SyncIssue.badData
    }
    return UploadReceipt(
      athlete: athlete, job: item.id, activity: item.activity_id,
      failed: !(item.error ?? "").isEmpty)
  }
  func upload(_ file: Data, for run: Run, athlete: Int64) async throws -> UploadReceipt {
    let fit = try FITArchive.unpack(file)
    // Never send an unrelated file, including a different activity on a reconnected account.
    guard let parsed = try? FIT.read(fit), parsed.count == 1, let first = parsed.first, first.valid,
      Transfer.same(first, run)
    else { throw SyncIssue.invalidArchive }
    var req = try request("uploads")
    req.httpMethod = "POST"
    let boundary = UUID().uuidString
    req.setValue("multipart/form-data; boundary=" + boundary, forHTTPHeaderField: "Content-Type")
    let label = Transfer.marker(run)
    var body = Data()
    for (name, value) in [("data_type", "fit"), ("external_id", label)] {
      body.append(
        Data(
          "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n"
            .utf8))
    }
    body.append(
      Data(
        "--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(label).fit\"\r\nContent-Type: application/octet-stream\r\n\r\n"
          .utf8))
    body.append(fit)
    body.append(Data("\r\n--\(boundary)--\r\n".utf8))
    req.httpBody = body
    return try await response(req, athlete: athlete)
  }
  func status(_ receipt: UploadReceipt) async throws -> UploadReceipt {
    guard receipt.activity == nil, !receipt.failed else { return receipt }
    let item = try await response(request("uploads/\(receipt.job)"), athlete: receipt.athlete)
    guard item.job == receipt.job else { throw SyncIssue.badData }
    return item
  }
}
