import SwiftUI

enum AdaptiveGlassVariant: Equatable, Sendable {
    case regular
    case clear
}

enum AdaptiveGlassShape: Equatable, Sendable {
    case rect(cornerRadius: CGFloat)
    case capsule
}

/// macOS 26 以降では `GlassEffectContainer` を使用し、macOS 14〜15 ではそのまま `content` を返す互換コンテナ。
struct AdaptiveGlassContainer<Content: View>: View {
    let spacing: CGFloat
    private let content: Content

    init(spacing: CGFloat = 8, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content
            }
        } else {
            content
        }
    }
}

extension View {
    /// macOS 26 以降では Liquid Glass (`.glassEffect`) を適用し、macOS 14〜15 では Material + 微細ボーダーへフォールバックする。
    @ViewBuilder
    func adaptiveGlass(
        variant: AdaptiveGlassVariant = .regular,
        shape: AdaptiveGlassShape = .rect(cornerRadius: 14),
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        if #available(macOS 26.0, *) {
            let baseGlass: Glass = (variant == .regular) ? .regular : .clear
            let tintedGlass: Glass = if let tint { baseGlass.tint(tint) } else { baseGlass }
            let finalGlass: Glass = interactive ? tintedGlass.interactive() : tintedGlass

            switch shape {
            case .rect(let cornerRadius):
                self.glassEffect(finalGlass, in: .rect(cornerRadius: cornerRadius))
            case .capsule:
                self.glassEffect(finalGlass, in: .capsule)
            }
        } else {
            self.modifier(
                FallbackGlassModifier(
                    variant: variant,
                    shape: shape,
                    tint: tint
                )
            )
        }
    }

    /// macOS 26 以降では `.glass` / `.glassProminent` ボタンスタイルを適用し、macOS 14〜15 では `.bordered` / `.borderedProminent` へフォールバックする。
    @ViewBuilder
    func adaptiveGlassButton(prominent: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            if prominent {
                self.buttonStyle(.glassProminent)
            } else {
                self.buttonStyle(.glass)
            }
        } else {
            if prominent {
                self.buttonStyle(.borderedProminent)
            } else {
                self.buttonStyle(.bordered)
            }
        }
    }

    /// macOS 15 以降では `.containerBackground(.ultraThinMaterial, for: .window)` を適用し、macOS 14 では標準背景へフォールバックする。
    @ViewBuilder
    func adaptiveWindowContainerBackground() -> some View {
        if #available(macOS 15.0, *) {
            self.containerBackground(.ultraThinMaterial, for: .window)
        } else {
            self.background(.ultraThinMaterial)
        }
    }
}

private struct FallbackGlassModifier: ViewModifier {
    let variant: AdaptiveGlassVariant
    let shape: AdaptiveGlassShape
    let tint: Color?

    func body(content: Content) -> some View {
        switch shape {
        case .rect(let cornerRadius):
            let rectShape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            content
                .background {
                    switch variant {
                    case .regular:
                        rectShape
                            .fill(.ultraThinMaterial)
                            .overlay {
                                if let tint {
                                    rectShape.fill(tint)
                                }
                            }
                    case .clear:
                        rectShape
                            .fill(Color.primary.opacity(0.025))
                            .overlay {
                                if let tint {
                                    rectShape.fill(tint)
                                }
                            }
                    }
                }
                .overlay {
                    rectShape
                        .strokeBorder(
                            Color.primary.opacity(variant == .regular ? 0.10 : 0.08),
                            lineWidth: 0.75
                        )
                }

        case .capsule:
            let capsuleShape = Capsule()
            content
                .background {
                    switch variant {
                    case .regular:
                        capsuleShape
                            .fill(.ultraThinMaterial)
                            .overlay {
                                if let tint {
                                    capsuleShape.fill(tint)
                                }
                            }
                    case .clear:
                        capsuleShape
                            .fill(Color.primary.opacity(0.025))
                            .overlay {
                                if let tint {
                                    capsuleShape.fill(tint)
                                }
                            }
                    }
                }
                .overlay {
                    capsuleShape
                        .strokeBorder(
                            Color.primary.opacity(variant == .regular ? 0.10 : 0.08),
                            lineWidth: 0.75
                        )
                }
        }
    }
}
