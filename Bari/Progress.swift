import SwiftUI

struct Prompt: Identifiable, Decodable {
    let id, title, message, kind: String
    let options: [String]
}

struct SigningProgress: View {
    @ObservedObject var model: SigningModel

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                ZStack {
                    if let percent = model.percent {
                        Circle().stroke(.secondary.opacity(0.14), lineWidth: 7)
                        Circle().trim(from: 0, to: CGFloat(percent) / 100)
                            .stroke(.indigo, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text("\(percent)%").font(.title3.bold().monospacedDigit())
                    } else {
                        ProgressView().controlSize(.large).tint(.indigo)
                    }
                }
                .frame(width: 96, height: 96)
                .accessibilityElement(children: .combine)
                Text(model.message).font(.title3.bold()).multilineTextAlignment(.center)
                if !model.note.isEmpty { Text(model.note).foregroundStyle(.secondary) }
                if model.waiting {
                    Button("Comprobar conexión") { Task { await model.run("check") } }
                        .buttonStyle(.borderedProminent)
                }
                if let question = model.question {
                    AnswerView(question: question, model: model)
                        .id(question.id)
                }
                Button("Cancelar operación", role: .cancel) {
                    Task { await model.run("cancel") }
                }
                .buttonStyle(.bordered)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct AnswerView: View {
    let question: Prompt
    @ObservedObject var model: SigningModel
    @State private var input = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(question.title).font(.headline)
            Text(question.message).fixedSize(horizontal: false, vertical: true)
            if question.kind != "choice" {
                Group {
                    switch question.kind {
                    case "code":
                        SecureField("Código de seis dígitos", text: $input)
                            .keyboardType(.numberPad).textContentType(.oneTimeCode)
                    case "password":
                        SecureField("Contraseña", text: $input).textContentType(.password)
                    default:
                        TextField("Respuesta", text: $input)
                    }
                }
                .autocorrectionDisabled().textInputAutocapitalization(.never)
                .textFieldStyle(.roundedBorder)
                Button("Continuar") {
                    let value = input
                    input = ""
                    Task { await model.run("answer", ["id": question.id, "value": value]) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(input.isEmpty || (question.kind == "code" && input.count != 6))
            }
            ForEach(question.options.indices, id: \.self) { index in
                Button {
                    input = ""
                    Task { await model.run("answer", ["id": question.id, "choice": index]) }
                } label: {
                    Text(question.options[index]).frame(maxWidth: .infinity, minHeight: 36)
                        .multilineTextAlignment(.center)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(18)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
        .privacySensitive()
        .onDisappear { input = "" }
    }
}
