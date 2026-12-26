import SwiftUI

struct Checkout: View {
  let count: Int
  let finish: () -> Void
  @Environment(\.accessibilityReduceMotion) private var reduce
  @GestureState private var offset: CGFloat = 0
  @State private var confirm = false
  @ScaledMetric private var height: CGFloat = 60
  var body: some View {
    GeometryReader { geo in
      let travel = max(1, geo.size.width - height)
      let distance = min(travel, max(0, offset))
      let fraction = Double(distance / travel)
      ZStack(alignment: .leading) {
        Text(L("slide") + " · \(count)").lineLimit(1).font(.headline).minimumScaleFactor(0.7)
          .padding(.leading, height + 6).padding(.trailing, 24)
          .frame(maxWidth: .infinity).opacity(1 - min(1, fraction * 2))
        Image(systemName: "cart.fill").font(.title3.weight(.semibold))
          .foregroundStyle(.white).frame(width: height - 10, height: height - 10)
          .background(Color.accentColor, in: Circle()).padding(5)
          .contentShape(Circle()).offset(x: distance)
          .gesture(
            DragGesture(minimumDistance: 3, coordinateSpace: .global)
              .updating($offset) { value, state, _ in state = value.translation.width }
              .onEnded { value in
                if travel > 60 && value.translation.width >= travel * 0.93 { finish() }
              }
          )
          .animation(reduce || offset > 0 ? nil : .snappy(duration: 0.28), value: distance)
      }
      .frame(width: geo.size.width, height: height)
      .glassEffect(.regular, in: Capsule())
    }
    .frame(height: height).frame(maxWidth: 390)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(L("checkout") + " · \(count)")
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { confirm = true }
    .confirmationDialog(L("checkout"), isPresented: $confirm) {
      Button(L("confirm"), action: finish)
    }
  }
}
