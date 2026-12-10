import SwiftUI

/// Igual que `@State`.
///
/// Con el SDK de macOS 27, `@State` se resuelve como una macro cuyo plugin
/// (`SwiftUIMacros`) solo trae Xcode, así que no compila con Command Line Tools.
/// Este envoltorio usa el tipo `State` directamente y compila en los dos casos.
@propertyWrapper
struct ViewState<Value>: DynamicProperty {
    private var storage: State<Value>

    init(wrappedValue: Value) {
        storage = State(initialValue: wrappedValue)
    }

    var wrappedValue: Value {
        get { storage.wrappedValue }
        nonmutating set { storage.wrappedValue = newValue }
    }

    var projectedValue: Binding<Value> { storage.projectedValue }
}
