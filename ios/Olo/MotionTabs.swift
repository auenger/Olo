import SwiftUI

enum MotionCategory: String, CaseIterable {
    case idle = "待机"
    case expressions = "表情与状态"
    case ambient = "天气与主题"
}

struct MotionTabs: View {
    @Binding var selection: MotionCategory

    var body: some View {
        HStack(spacing: 0) {
            ForEach(MotionCategory.allCases, id: \.self) { category in
                let selected = selection == category
                Button {
                    selection = category
                } label: {
                    Text(uiText(category.rawValue))
                        .font(.subheadline.weight(selected ? .semibold : .regular))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(.background)
                                    .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("motion.tab.\(category)")
            }
        }
        .padding(3)
        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 13))
    }
}
