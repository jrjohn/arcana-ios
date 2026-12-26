//
//  RefusedChangesCard.swift
//  arcana-ios
//

import SwiftUI

/// Lists the changes the server refused and lets the user decide what happens to them
struct RefusedChangesCard: View {
    let changes: [PendingChange]
    let onResend: () -> Void
    let onDiscard: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(L10n.Sync.refusedTitle.localized, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 14, weight: .semibold))
            ForEach(changes) { change in
                Text(Self.text(for: change))
                    .font(.system(size: 13))
            }
            Text(L10n.Sync.refusedHint.localized)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            HStack {
                Button(L10n.Sync.resend.localized, action: onResend)
                    .accessibilityIdentifier("ResendRefusedChangesButton")
                Spacer()
                Button(L10n.Sync.discard.localized, role: .destructive, action: onDiscard)
                    .accessibilityIdentifier("DiscardRefusedChangesButton")
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.red.opacity(0.1))
        .cornerRadius(12)
        .padding(.horizontal)
        .padding(.top, 8)
    }

    static func text(for change: PendingChange) -> String {
        let key: LocalizedKey
        switch change.operation {
        case .create: key = L10n.Sync.refusedCreate
        case .update: key = L10n.Sync.refusedUpdate
        case .delete: key = L10n.Sync.refusedDelete
        }
        return key.localized(change.user.fullName, change.refusal ?? "")
    }
}
