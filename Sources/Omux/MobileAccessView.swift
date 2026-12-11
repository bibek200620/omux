import AppKit
import CoreImage.CIFilterBuiltins
import Darwin
import OmuxSessions
import SwiftUI

struct MobileAccessView: View {
    let host: RemoteSessionHost
    let deviceSharing: DesktopDeviceSharing
    let account: BrowserAccount
    let workspaceID: UUID
    @Environment(\.dismiss) private var dismiss
    @AppStorage(TailscaleSession.preference) private var connectTailscale = false
    @ViewState private var selectedAddress: String?
    @ViewState private var addresses: [String] = []
    @ViewState private var copied = false
    @ViewState private var confirmationCode = ""
    @ViewState private var qr: NSImage?
    @ViewState private var currentWorkspaceOnly = true
    @ViewState private var readOnly = true

    private var address: String {
        if let approved = host.approvedAddress { return approved }
        if let selectedAddress, addresses.contains(selectedAddress) { return selectedAddress }
        return addresses.first ?? ""
    }

    private var pairing: SessionPairing? { host.pairing(for: address) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Mobile Access").font(.title2.weight(.semibold))
            if let status = deviceSharing.status, host.enabled {
                Text(status).foregroundStyle(.secondary)
            } else if host.enabled, account.identity != nil {
                Text("Updating your Omnix device list…").foregroundStyle(.secondary)
            }
            if host.enabled {
                Text("Pair a Phone")
                    .font(.headline)
                Text("Invitations expire after two minutes. Confirm the code shown on your phone.")
                    .foregroundStyle(.secondary)
                Picker("Network", selection: Binding(get: { address }, set: { selectedAddress = $0 })) {
                    if !address.isEmpty, !addresses.contains(address) {
                        Text("Previously selected network is unavailable").tag(address)
                    }
                    ForEach(addresses, id: \.self) { value in
                        Text("\(Self.isPrivateTunnelAddress(value) ? "Tailscale" : "Local network") · \(value)").tag(value)
                    }
                    if addresses.isEmpty { Text("No available network").tag("") }
                }
                .disabled(host.approvedAddress != nil)
                Text(Self.isPrivateTunnelAddress(address)
                     ? "Use Tailscale on both devices to connect from another network."
                     : "This network works on the same Wi-Fi. Choose Tailscale to connect from elsewhere.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Current workspace only", isOn: $currentWorkspaceOnly)
                    .disabled(host.starting || host.invitationPort != nil)
                if currentWorkspaceOnly {
                    Text("Phones paired to one workspace have view-only access.").foregroundStyle(.secondary)
                } else {
                    Toggle("View only", isOn: $readOnly)
                        .disabled(host.starting || host.invitationPort != nil)
                    if !readOnly {
                        Text("Full control lets this phone run commands with your Mac account’s permissions.")
                            .foregroundStyle(.secondary)
                    }
                }
                if host.starting {
                    ProgressView("Creating invitation…").controlSize(.small)
                } else if host.invitationPort == nil {
                    Button("Create Invitation") {
                        host.issueInvitation(access: .init(workspaceID: currentWorkspaceOnly ? workspaceID : nil,
                                                           readOnly: readOnly), address: address)
                    }.buttonStyle(.borderedProminent).disabled(!addresses.contains(address))
                }
                if host.waitingForApproval {
                    TextField("Code shown on your phone", text: $confirmationCode)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { confirm() }
                    HStack {
                        Button("Confirm Phone") { confirm() }
                            .buttonStyle(.borderedProminent)
                            .disabled(confirmationCode.utf8.count != 6)
                        Button("Cancel Invitation") { host.cancelInvitation() }
                    }
                } else if host.invitationPort != nil {
                    HStack(alignment: .center, spacing: 15) {
                        if let qr {
                            Image(nsImage: qr)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .padding(10)
                                .frame(width: 158, height: 158)
                                .background(.white, in: RoundedRectangle(cornerRadius: 6))
                                .accessibilityLabel("Mobile pairing QR code")
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            Button(copied ? "Copied" : "Copy Pairing Link") { copyLink() }.disabled(pairing == nil)
                            Button("Cancel Invitation") { host.cancelInvitation() }
                        }
                    }
                }
                if !host.devices.isEmpty {
                    Text("Paired Phones").font(.headline)
                    ForEach(host.devices) { device in
                        HStack {
                            VStack(alignment: .leading) {
                                Text("Phone paired \(device.pairedAt.formatted(date: .omitted, time: .shortened))")
                                Text("\(device.access.readOnly ? "View only" : "Full control") · \(device.access.workspaceID == nil ? "All workspaces" : "One workspace")")
                                    .font(.caption).foregroundStyle(.secondary)
                                if !device.access.readOnly {
                                    Toggle("Allow Codex approvals", isOn: Binding(
                                        get: { host.approvalDevices.contains(device.id) },
                                        set: { host.setCodexApprovals($0, for: device.id) }
                                    ))
                                    .help("Let this phone review and choose an option in a Codex terminal permission prompt.")
                                }
                            }
                            Spacer()
                            Button("Revoke", role: .destructive) { host.revoke(device.id) }
                        }
                    }
                }
            } else {
                Text(account.identity == nil
                     ? "View or control terminals from a paired phone while this Mac is unlocked."
                     : "Enable Mobile Access to show this Mac on phones signed in to your Omnix account.")
                    .foregroundStyle(.secondary)
                Button("Enable Mobile Access") {
                    refreshAddresses()
                    host.start()
                }
                .buttonStyle(.borderedProminent)
            }

            if let error = host.error {
                Text(error).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Toggle("Connect Tailscale while Omux is open", isOn: $connectTailscale)
                .help("Omux disconnects Tailscale when it quits if Omux started the connection.")
            if !addresses.contains(where: Self.isPrivateTunnelAddress) {
                Link("Set Up Tailscale for Access Away from Home",
                     destination: URL(string: "https://tailscale.com/docs/install/mac")!)
                    .font(.caption)
            }
            Divider()
            HStack {
                if host.enabled {
                    Button("Turn Off Mobile Access") {
                        host.stop()
                    }
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(22)
        .frame(width: 440)
        .task {
            while !Task.isCancelled {
                refreshAddresses()
                try? await Task.sleep(for: .seconds(3))
            }
        }
        .onChange(of: pairing?.link, initial: true) { _, link in
            qr = link.flatMap(Self.makeQR)
            copied = false
        }
    }

    private func confirm() {
        host.confirmPairing(code: confirmationCode)
        confirmationCode = ""
    }

    private func copyLink() {
        guard let pairing else { return }
        NSPasteboard.general.clearContents()
        copied = NSPasteboard.general.setString(pairing.link, forType: .string)
    }

    private func refreshAddresses() {
        addresses = Self.ipv4Addresses()
    }

    static func isPrivateTunnelAddress(_ address: String) -> Bool {
        let numbers = address.split(separator: ".").compactMap { UInt8($0) }
        return numbers.count == 4 && numbers[0] == 100 && (64...127).contains(numbers[1])
    }

    private static func makeQR(_ link: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(link.utf8)
        guard let output = filter.outputImage,
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }

    static func ipv4Addresses() -> [String] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let head else { return [] }
        defer { freeifaddrs(head) }
        var local: [String] = []
        var privateTunnel: [String] = []
        var current: UnsafeMutablePointer<ifaddrs>? = head
        while let entry = current {
            let value = entry.pointee
            current = value.ifa_next
            guard value.ifa_flags & UInt32(IFF_UP) != 0, value.ifa_flags & UInt32(IFF_LOOPBACK) == 0,
                  let address = value.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) else { continue }
            var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let ip = String(decoding: text.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            let numbers = ip.split(separator: ".").compactMap { UInt8($0) }
            guard numbers.count == 4 else { continue }
            let tunnel = String(cString: value.ifa_name).hasPrefix("utun")
            if tunnel && isPrivateTunnelAddress(ip) {
                privateTunnel.append(ip)
            } else if !tunnel && (numbers[0] == 10
                        || (numbers[0] == 172 && (16...31).contains(numbers[1]))
                        || (numbers[0] == 192 && numbers[1] == 168)) {
                local.append(ip)
            }
        }
        var seen: Set<String> = []
        return (privateTunnel + local).filter { seen.insert($0).inserted }
    }
}
