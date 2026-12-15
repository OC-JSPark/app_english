/// 공장 공통 디자인.
///
/// 앱은 `AppTheme.light(brand: ...)`로 테마를 만들고,
/// 화면에서는 `AppButton`, `AppCard` 같은 공통 위젯을 쓴다.
/// 앱마다 다른 것은 [AppBrand](브랜드 색·폰트) 하나뿐이다.
///
/// 공통 위젯(앱 종류와 무관한 범용 부품만 둔다):
/// - 진행: [ProgressDots], [AppProgressBar], [SegmentedProgressBar], [ProgressRing]
/// - 주간 체크: [WeekCheckStrip]
/// - 레이아웃: [StepFormScaffold], [BottomCtaBar], [SectionHeader], [ChipFilterBar], [HorizontalCardList]
/// - 표시: [StatusBadge], [StepListTile], [StatTile], [MonthCalendar], [MiniBarChart], [MiniLineChart], [PairedBarChart]
/// - 타이머: [TimerRing], [CountdownRing]
/// - 선택: [ChoiceCard], [MultipleChoiceList]
/// - 상태·대화상자: [LoadingView], [ErrorView], [EmptyState], [showAppBottomSheet], [showConfirmDialog], [showTypeToConfirmDialog]
library;

export 'src/brand.dart';
export 'src/theme.dart';
export 'src/tokens.dart';
export 'src/widgets/app_button.dart';
export 'src/widgets/app_card.dart';
export 'src/widgets/badges_tiles.dart';
export 'src/widgets/charts.dart';
export 'src/widgets/choice.dart';
export 'src/widgets/empty_state.dart';
export 'src/widgets/feedback.dart';
export 'src/widgets/layout.dart';
export 'src/widgets/progress.dart';
export 'src/widgets/timer_ring.dart';
export 'src/widgets/week_check_strip.dart';
