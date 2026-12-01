/// Read the saved criterion snapshot rather than the current activity rubric.
/// Historical records without a snapshot retain the original four criteria.
class ReportCriterion {
  final String id;
  final String name;
  final double? score;
  final double? maxMarks;

  const ReportCriterion(this.id, this.name, this.score, this.maxMarks);

  String get columnKey => '$id\u001f$name\u001f$maxMarks';
  String get label => maxMarks == null ? name : '$name (/${formatReportNumber(maxMarks!)})';
}

String reportText(Object? value, [String fallback = '']) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? fallback : text;
}

double? reportNumber(Object? value) {
  final result = value is num ? value.toDouble() : double.tryParse('${value ?? ''}');
  return result != null && result.isFinite ? result : null;
}

String formatReportNumber(double value) => value == value.roundToDouble()
    ? value.toInt().toString() : value.toStringAsFixed(2);

class ReportEvaluation {
  final Map<String, dynamic> data;
  final List<ReportCriterion> criteria;
  final double? total;
  final double? maximum;

  ReportEvaluation._(this.data, this.criteria, this.total, this.maximum);

  String get activityName => reportText(data['activityName'] ?? data['labName'] ?? data['activityTitle'] ?? data['title'], 'Lab Activity');
  String get activityKey => reportText(data['activityId'], 'legacy:$activityName');

  factory ReportEvaluation.fromMap(Map<String, dynamic> data) {
    final criteria = <ReportCriterion>[];
    final raw = data['criteria'];
    final scores = data['criteriaScores'];
    if (raw is List && raw.isNotEmpty) {
      for (var i = 0; i < raw.length; i++) {
        final item = raw[i];
        if (item is! Map) continue;
        final id = reportText(item['id'], 'criterion_${i + 1}');
        criteria.add(ReportCriterion(
          id,
          reportText(item['name'] ?? item['title'], id),
          scores is Map ? reportNumber(scores[id]) : null,
          reportNumber(item['maxMarks']),
        ));
      }
    } else if (scores is Map && scores.isNotEmpty) {
      for (final entry in scores.entries) {
        final id = entry.key.toString();
        criteria.add(ReportCriterion(id, id, reportNumber(entry.value), null));
      }
    } else {
      const legacy = <String, List<String>>{
        'Technical Skills': ['technicalSkills', 'technicalSkill', 'technical'],
        'Teamwork': ['teamwork', 'teamWork', 'teamworkSkills'],
        'Documentation': ['documentation', 'documentationSkills'],
        'Overall Performance': ['overallPerformance', 'overall', 'performance'],
      };
      for (final entry in legacy.entries) {
        double? score;
        for (final key in entry.value) {
          score = reportNumber(data[key]);
          if (score != null) break;
        }
        // The original fixed rubric was out of 10 per criterion.
        criteria.add(ReportCriterion(entry.value.first, entry.key, score, 10));
      }
    }
    final total = reportNumber(data['totalScore']) ??
        (criteria.isNotEmpty && criteria.every((c) => c.score != null)
            ? criteria.fold<double>(0, (sum, c) => sum + c.score!) : null);
    final maximum = reportNumber(data['maxScore']) ??
        (criteria.isNotEmpty && criteria.every((c) => c.maxMarks != null)
            ? criteria.fold<double>(0, (sum, c) => sum + c.maxMarks!) : null);
    return ReportEvaluation._(data, criteria, total, maximum);
  }
}
