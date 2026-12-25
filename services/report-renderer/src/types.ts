import { z } from 'zod';

export const ReportModelSchema = z.object({
  report_id: z.string().uuid(),
  school_name: z.string().min(1).max(200),
  period_start: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
  period_end: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
  summary_data: z.object({
    total_students: z.number().int().nonnegative().default(0),
    active_students: z.number().int().nonnegative().default(0),
    overall_attendance_rate: z.number().min(0).max(1).nullable().default(null),
    overall_average_stars: z.number().min(0).max(5).nullable().default(null),
    total_memorized_ayahs: z.number().int().nonnegative().default(0),
    groups: z.array(z.object({
      group_name: z.string().max(200), total_students: z.number().int().nonnegative(),
      attendance_rate: z.number().min(0).max(1).nullable().default(null),
      total_memorized_ayahs: z.number().int().nonnegative(),
    })).max(500).default([]),
    students_by_progress: z.array(z.object({
      student_name: z.string().max(200), memorized_ayahs: z.number().int().nonnegative(),
      attendance_rate: z.number().min(0).max(1).nullable().default(null),
      average_stars: z.number().min(0).max(5).nullable().default(null),
    })).max(10000).default([]),
  }).strict(),
}).strict();

export type ReportModel = z.infer<typeof ReportModelSchema>;
