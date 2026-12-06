import SwiftData
import SwiftUI
import UIKit

struct LoadRollSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    @State private var name = ""
    @State private var dateStamp = true
    @State private var selection: FilmStock? = .portra400
    @State private var errorMessage: String?

    private var stock: FilmStock { selection ?? .portra400 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    canisterCarousel

                    VStack(spacing: 6) {
                        Text(stock.displayName)
                            .font(.system(.title3, design: .monospaced).bold())
                        Text(stock.tagline)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal)
                    .frame(minHeight: 80, alignment: .top)

                    VStack(spacing: 0) {
                        TextField("Roll name (optional), e.g. Weekend Walk", text: $name)
                            .submitLabel(.done)
                            .padding()
                        Divider()
                        Toggle("Analog date stamp", isOn: $dateStamp)
                            .tint(.orange)
                            .padding()
                    }
                    .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
                    .padding(.horizontal)

                    Text("Film and date stamp are locked until all \(FilmRoll.capacity) frames are shot.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Button(action: load) {
                        Text("LOAD ROLL")
                            .font(.system(.headline, design: .monospaced).bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(stock.accentColor, in: RoundedRectangle(cornerRadius: 14))
                            .foregroundStyle(.black)
                    }
                    .padding(.horizontal)
                }
                .padding(.vertical)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Load Film Roll")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .alert("Could not load roll", isPresented: .constant(errorMessage != nil)) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
        .preferredColorScheme(.dark)
    }

    private var canisterCarousel: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 18) {
                ForEach(FilmStock.allCases) { item in
                    FilmCanisterView(stock: item)
                        .scaleEffect(item == stock ? 1 : 0.84)
                        .opacity(item == stock ? 1 : 0.55)
                        .shadow(color: item == stock ? item.accentColor.opacity(0.45) : .clear, radius: 18)
                        .animation(.spring(duration: 0.3), value: selection)
                        .onTapGesture { withAnimation { selection = item } }
                        .accessibilityLabel(item.displayName)
                        .accessibilityAddTraits(item == stock ? [.isButton, .isSelected] : .isButton)
                        .id(item)
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, 120, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $selection, anchor: .center)
        .scrollIndicators(.hidden)
        .frame(height: 220)
    }

    private func load() {
        // Only one roll can be in the camera at a time.
        let descriptor = FetchDescriptor<FilmRoll>(predicate: #Predicate { $0.statusRaw != "developed" })
        do {
            guard try context.fetchCount(descriptor) == 0 else {
                dismiss()
                return
            }
            let roll = FilmRoll(name: name, stock: stock, dateStampEnabled: dateStamp)
            context.insert(roll)
            try context.save()
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// A drawn 35mm cassette.
struct FilmCanisterView: View {
    let stock: FilmStock

    private let metal = LinearGradient(colors: [Color(white: 0.25), Color(white: 0.75), Color(white: 0.2)],
                                       startPoint: .leading, endPoint: .trailing)

    var body: some View {
        VStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 3).fill(metal).frame(width: 40, height: 18)
            RoundedRectangle(cornerRadius: 5).fill(metal).frame(width: 118, height: 16)
            ZStack {
                Rectangle().fill(stock.secondaryColor)
                VStack(spacing: 8) {
                    Rectangle().fill(stock.accentColor).frame(height: 10)
                    Spacer(minLength: 0)
                    Text(stock.badgeLabel)
                        .font(.system(size: 13, weight: .heavy, design: .monospaced))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                    Text("\(stock.iso)")
                        .font(.system(size: 34, weight: .black, design: .rounded))
                        .foregroundStyle(stock.accentColor)
                    Text("24 EXP")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.7))
                    Spacer(minLength: 0)
                    Rectangle().fill(stock.accentColor).frame(height: 10)
                }
                LinearGradient(colors: [.black.opacity(0.45), .white.opacity(0.14), .black.opacity(0.5)],
                               startPoint: .leading, endPoint: .trailing)
            }
            .frame(width: 112, height: 150)
            RoundedRectangle(cornerRadius: 5).fill(metal).frame(width: 118, height: 16)
        }
        .frame(width: 130)
        .contentShape(Rectangle())
    }
}
