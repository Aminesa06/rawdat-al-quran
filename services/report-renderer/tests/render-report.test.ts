import { describe, expect, it } from 'vitest';
import { buildHtml } from '../src/render-report.js';
import { ReportModel } from '../src/types.js';

const model: ReportModel = {
  report_id: '00000000-0000-0000-0000-000000000001', school_name: 'مدرسة روضة القرآن', period_start: '2026-11-01', period_end: '2026-11-30',
  summary_data: { total_students: 2, active_students: 2, overall_attendance_rate: .9, overall_average_stars: 4.5, total_memorized_ayahs: 20,
    groups: [{ group_name: 'الفوج الأول', total_students: 2, attendance_rate: .9, total_memorized_ayahs: 20 }],
    students_by_progress: [{ student_name: 'محمد بن علي', memorized_ayahs: 20, attendance_rate: .9, average_stars: 4.5 }] },
};

describe('Arabic report template', () => {
  it('keeps RTL, Arabic text, and embedded font declarations', () => {
    const html = buildHtml(model);
    expect(html).toContain('<html lang="ar" dir="rtl">');
    expect(html).toContain('مدرسة روضة القرآن');
    expect(html).toContain('IBMPlexArabic');
    expect(html).toContain('محمد بن علي');
  });
});
