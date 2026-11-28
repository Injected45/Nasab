/// One of the five documentation stages of the single connected tree.
///
/// Stages 1-2 are recorded as chains (فلان بن فلان بن فلان) taken from the
/// source documents; branching (البطون والفروع) belongs to the stages that
/// follow Bar'as.
class NasabStage {
  const NasabStage(
    this.number,
    this.title,
    this.subtitle, {
    this.branching = false,
  });

  final int number;
  final String title;
  final String subtitle;

  /// true: descendants are recorded as a branching tree, not a single chain.
  final bool branching;
}

const int kFirstStage = 1;
const int kLastStage = 5;

const List<NasabStage> kStages = [
  NasabStage(
    1,
    'من آدم عليه السلام إلى رسول الله وعائلته',
    'سلسلة النسب إلى رسول الله صلى الله عليه وسلم، ثم أعمامه وعمّاته وأولاده وأحفاده، كلٌّ تحت أبيه.',
    branching: true,
  ),
  NasabStage(
    2,
    'من برعاص إلى رسول الله صلى الله عليه وسلم',
    'شهادة النسب الشريف: من الحسيب النسيب الشريف محمد الملقب برعاص صعودًا إلى علي بن أبي طالب وفاطمة الزهراء بنت رسول الله.',
  ),
  NasabStage(
    3,
    'المرحلة الثالثة',
    'ذرية برعاص — يُحدَّد نطاقها لاحقًا.',
    branching: true,
  ),
  NasabStage(
    4,
    'المرحلة الرابعة',
    'ذرية برعاص — يُحدَّد نطاقها لاحقًا.',
    branching: true,
  ),
  NasabStage(
    5,
    'المرحلة الخامسة',
    'ذرية برعاص — يُحدَّد نطاقها لاحقًا.',
    branching: true,
  ),
];

NasabStage stageOf(int number) =>
    kStages.firstWhere((s) => s.number == number, orElse: () => kStages.last);
