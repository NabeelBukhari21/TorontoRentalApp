//
//  ExpenseEditorView.swift
//  RentalApp (Purrperty)
//
//  Accounting — Add or edit one expense. Scan the receipt with the camera
//  (VisionKit's document scanner) or pick a photo of it; the text is read on
//  the phone and fills the form. A repair's cost follows the repair, so only
//  its category and words can change here.
//

import SwiftUI
import PhotosUI
import VisionKit

struct ExpenseEditorView: View {

    @State private var draft: ExpenseDraft
    let startsWithScan: Bool
    let properties: [(id: String, name: String)]
    let viewModel: AccountingViewModel

    @State private var amountText: String
    @State private var taxText: String
    @State private var isScanning = false
    @State private var photo: PhotosPickerItem?
    @State private var isPickingPhoto = false
    @State private var isReading = false
    @State private var readNote: String?
    @State private var isSaving = false
    @Environment(\.dismiss) private var dismiss

    init(draft: ExpenseDraft, startsWithScan: Bool, properties: [(id: String, name: String)], viewModel: AccountingViewModel) {
        _draft = State(initialValue: draft)
        self.startsWithScan = startsWithScan
        self.properties = properties
        self.viewModel = viewModel
        _amountText = State(initialValue: draft.amount > 0 ? Self.text(draft.amount) : "")
        _taxText = State(initialValue: draft.salesTax.map(Self.text) ?? "")
    }

    private var isRepair: Bool { draft.source == .repair }
    private var canScanWithCamera: Bool { VNDocumentCameraViewController.isSupported }

    var body: some View {
        Form {
            if !isRepair {
                Section {
                    if canScanWithCamera {
                        Button("Scan a receipt", systemImage: "doc.viewfinder") { isScanning = true }
                    }
                    Button(canScanWithCamera ? "Use a photo instead" : "Choose a photo of the receipt", systemImage: "photo") {
                        isPickingPhoto = true
                    }
                    if isReading {
                        HStack { ProgressView(); Text("Reading the receipt…") }
                    } else if let readNote {
                        Text(readNote)
                            .font(DS.Typography.brand(.caption, weight: .medium))
                            .foregroundStyle(DS.Colors.textSecondary)
                    }
                    if let receipt = draft.receipt, let image = UIImage(data: receipt) {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 160)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .accessibilityLabel("The receipt")
                    }
                } footer: {
                    Text("Read on your phone; nothing is sent anywhere until you save. Check what it filled in.")
                }
                .inkFormRows()
            }

            Section {
                TextField("Amount, tax included", text: $amountText)
                    .keyboardType(.decimalPad)
                    .disabled(isRepair)
                TextField("GST/HST in it (optional)", text: $taxText)
                    .keyboardType(.decimalPad)
                DatePicker("Date", selection: $draft.spentOn, in: ...Date.now, displayedComponents: .date)
                    .disabled(isRepair)
            } footer: {
                if isRepair { Text("This came from a repair. Change its cost on the repair and it follows.") }
            }
            .inkFormRows()

            Section {
                Picker("Category", selection: $draft.category) {
                    ForEach(ExpenseCategory.pickable) { category in
                        Text(category.t776Line.map { "\(category.title) · \($0)" } ?? category.title).tag(category)
                    }
                }
                Picker("Property", selection: $draft.propertyID) {
                    Text("Shared by all").tag(String?.none)
                    ForEach(properties, id: \.id) { Text($0.name).tag(Optional($0.id)) }
                }
                .disabled(isRepair)
            } footer: {
                Text(draft.category.hint)
            }
            .inkFormRows()

            Section {
                TextField("Who it's from", text: $draft.vendor)
                TextField("What it was for", text: $draft.description, axis: .vertical)
            }
            .inkFormRows()

            if let problem = draft.problem, !amountText.isEmpty {
                Section { Text(problem).foregroundStyle(DS.Colors.danger) }
                    .listRowBackground(Color.clear)
            }
        }
        .inkList()
        .navigationTitle(draft.id == nil ? "Add an expense" : "Expense")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    isSaving = true
                    Task {
                        if await viewModel.save(draft) { dismiss() }
                        isSaving = false
                    }
                }
                .disabled(draft.problem != nil || isSaving || isReading)
            }
        }
        .onChange(of: amountText) { draft.amount = Self.decimal(amountText) ?? 0 }
        .onChange(of: taxText) { draft.salesTax = Self.decimal(taxText) }
        .photosPicker(isPresented: $isPickingPhoto, selection: $photo, matching: .images)
        .onChange(of: photo) {
            guard let photo else { return }
            Task {
                if let data = try? await photo.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    await read(image)
                }
            }
        }
        .fullScreenCover(isPresented: $isScanning) {
            DocumentScanner { image in
                isScanning = false
                if let image { Task { await read(image) } }
            }
            .ignoresSafeArea()
        }
        .task {
            guard startsWithScan, draft.receipt == nil else { return }
            if canScanWithCamera { isScanning = true } else { isPickingPhoto = true }
        }
    }

    /// Reads the receipt and fills what's still blank.
    private func read(_ image: UIImage) async {
        isReading = true
        defer { isReading = false }
        draft.receipt = image.jpegData(compressionQuality: 0.7)
        let reading = await ReceiptReader.read(image)
        if let total = reading.total, amountText.isEmpty { amountText = Self.text(total) }
        if let tax = reading.salesTax, taxText.isEmpty { taxText = Self.text(tax) }
        if let date = reading.date { draft.spentOn = date }
        if let vendor = reading.vendor, draft.vendor.isEmpty { draft.vendor = vendor }
        if let category = reading.category { draft.category = category }
        draft.source = .receipt
        let found = [reading.vendor != nil ? "who it's from" : nil, reading.total != nil ? "the total" : nil,
                     reading.date != nil ? "the date" : nil, reading.salesTax != nil ? "the tax" : nil].compactMap { $0 }
        readNote = found.isEmpty ? "Couldn't read much from that one. Fill it in below; the receipt is kept with it."
            : "Filled in \(found.formatted(.list(type: .and))). Check it before saving."
    }

    private nonisolated static func text(_ value: Decimal) -> String {
        value.formatted(.number.precision(.fractionLength(2)).grouping(.never))
    }

    private nonisolated static func decimal(_ text: String) -> Decimal? {
        let cleaned = text.replacingOccurrences(of: "$", with: "").replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? nil : Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX"))
    }
}

/// VisionKit's document camera; hands back the first page.
struct DocumentScanner: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let done: (UIImage?) -> Void
        init(done: @escaping (UIImage?) -> Void) { self.done = done }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            done(scan.pageCount > 0 ? scan.imageOfPage(at: 0) : nil)
        }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { done(nil) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { done(nil) }
    }
}
