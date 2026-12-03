import SwiftUI
import SysbarCore

/// The words Dictation should expect, and the fixes it applies to what it writes: names and terms the
/// model is told about before it listens, and pairs of what it heard and what to type instead.
struct DictationVocabularyGroup: View {
    @ObservedObject var preferences: Preferences
    @State private var newWord = ""
    @State private var newHeard = ""
    @State private var newWritten = ""

    var body: some View {
        SettingsGroup(
            title: L("Vocabulary"),
            footer: L("Words are names and terms the model is told to expect, which makes it more likely to spell them as you do. For a word it still gets wrong, add a fix: fixes change what it writes, wherever it writes it.")
        ) {
            VStack(alignment: .leading, spacing: 10) {
                Text(L("Words")).fontWeight(.medium)
                if !preferences.dictationWords.isEmpty {
                    DictationChipFlow(spacing: 6) {
                        ForEach(preferences.dictationWords, id: \.self) { word in
                            chip(word)
                        }
                    }
                }
                HStack(spacing: 8) {
                    TextField(L("Add a name or term"), text: $newWord)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(addWord)
                    Button(L("Add"), action: addWord)
                        .disabled(newWord.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            RowDivider(inset: 12)

            VStack(alignment: .leading, spacing: 8) {
                Text(L("Fixes")).fontWeight(.medium)
                ForEach(Array(preferences.dictationReplacements.enumerated()), id: \.offset) { index, fix in
                    HStack(spacing: 8) {
                        Text(fix.heard).foregroundStyle(.secondary).lineLimit(1)
                        Image(systemName: "arrow.right").font(.caption).foregroundStyle(.tertiary)
                        Text(fix.written).lineLimit(1)
                        Spacer(minLength: 8)
                        Button { preferences.dictationReplacements.remove(at: index) } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                        .help(L("Remove"))
                        .accessibilityLabel(L("Remove"))
                    }
                    .accessibilityElement(children: .combine)
                }
                HStack(spacing: 8) {
                    TextField(L("When it writes"), text: $newHeard)
                        .textFieldStyle(.roundedBorder)
                    Image(systemName: "arrow.right").font(.caption).foregroundStyle(.tertiary)
                    TextField(L("Type instead"), text: $newWritten)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(addFix)
                    Button(L("Add"), action: addFix)
                        .disabled(newHeard.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
    }

    private func chip(_ word: String) -> some View {
        HStack(spacing: 4) {
            Text(word).lineLimit(1)
            Button { preferences.dictationWords.removeAll { $0 == word } } label: {
                Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .accessibilityLabel(L("Remove"))
        }
        .font(.callout)
        .padding(.leading, 9)
        .padding(.trailing, 7)
        .padding(.vertical, 3)
        .background(Capsule().fill(.quaternary.opacity(0.7)))
        .accessibilityElement(children: .combine)
    }

    /// Adds what was typed, which may be several words split by commas.
    private func addWord() {
        let words = newWord.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        for word in words where !preferences.dictationWords.contains(word) {
            preferences.dictationWords.append(word)
        }
        newWord = ""
    }

    private func addFix() {
        let heard = newHeard.trimmingCharacters(in: .whitespaces)
        guard !heard.isEmpty else { return }
        preferences.dictationReplacements.append(
            DictationReplacement(heard: heard, written: newWritten.trimmingCharacters(in: .whitespaces))
        )
        newHeard = ""
        newWritten = ""
    }
}

/// Lays chips out in rows, starting a new row when the next does not fit.
private struct DictationChipFlow: Layout {
    let spacing: CGFloat

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let widened = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            if widened > width, !row.indices.isEmpty {
                rows.append(row)
                row = Row()
            }
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}
