import { Type } from 'class-transformer';
import {
  ArrayMaxSize,
  ArrayNotEmpty,
  IsArray,
  IsBoolean,
  IsDateString,
  IsIn,
  IsInt,
  IsNotEmpty,
  IsOptional,
  IsString,
  Matches,
  Max,
  MaxLength,
  Min,
  ValidateIf,
  ValidateNested,
} from 'class-validator';
import {
  CareDuration,
  City,
  AdhocHours,
  DutyType,
  FeedingType,
  FrequencyOfCare,
  Gender,
  Language,
  MedicalCondition,
  Religion,
  ToiletAssistance,
  Validation,
  VitalMonitoringType,
} from '@vitacare/shared-constants';

export class CareReceiverDto {
  // Brand-new field (care_receivers previously had no name at all) — same
  // name-validation convention as every other name field in this product
  // (RegisterDto.full_name etc.): letters/spaces only, 24 chars max.
  @Matches(Validation.NAME_REGEX, { message: 'PROFILE_020' })
  @MaxLength(Validation.NAME_MAX_LENGTH, { message: 'PROFILE_022' })
  patient_name!: string;

  @IsInt({ message: 'GEN_001' })
  @Min(1, { message: 'GEN_001' })
  @Max(120, { message: 'GEN_001' })
  age!: number;

  @IsIn(Object.values(Gender), { message: 'GEN_001' })
  gender!: Gender;

  @IsInt({ message: 'GEN_001' })
  @Min(1, { message: 'GEN_001' })
  @Max(300, { message: 'GEN_001' })
  weight_kg!: number;

  @IsIn(Object.values(FeedingType), { message: 'GEN_001' })
  feeding_type!: FeedingType;

  // Not required — defaults to false ("no health conditions") when omitted.
  @IsOptional()
  @IsBoolean({ message: 'GEN_001' })
  has_medical_condition?: boolean;

  @ValidateIf((o: CareReceiverDto) => !!o.has_medical_condition)
  @IsArray({ message: 'GEN_001' })
  @IsIn(Object.values(MedicalCondition), { each: true, message: 'GEN_001' })
  medical_conditions?: MedicalCondition[];

  // Free-text detail for the 'other' MedicalCondition option — the
  // admin-web form only ever sends it when 'other' is actually selected,
  // but the backend doesn't need to enforce that itself.
  @IsOptional()
  @IsString({ message: 'GEN_001' })
  @MaxLength(500, { message: 'GEN_001' })
  medical_condition_other?: string;

  // A single choice, submitted as a 1-element array to keep the storage
  // shape unchanged (toilet_assistance stays a JSONB array column with no
  // DB-level CHECK) even though the form is now a single-select dropdown —
  // ArrayMaxSize(1) enforces that only one value is ever accepted.
  @IsArray({ message: 'GEN_001' })
  @ArrayNotEmpty({ message: 'GEN_001' })
  @ArrayMaxSize(1, { message: 'GEN_001' })
  @IsIn(Object.values(ToiletAssistance), { each: true, message: 'GEN_001' })
  toilet_assistance!: ToiletAssistance[];

  // Free-text detail for the 'others' ToiletAssistance option.
  @IsOptional()
  @IsString({ message: 'GEN_001' })
  @MaxLength(500, { message: 'GEN_001' })
  toilet_assistance_other?: string;

  // Not required — defaults to false ("monitoring not required") when omitted.
  @IsOptional()
  @IsBoolean({ message: 'GEN_001' })
  requires_vital_monitoring?: boolean;

  @ValidateIf((o: CareReceiverDto) => !!o.requires_vital_monitoring)
  @IsArray({ message: 'GEN_001' })
  @ArrayNotEmpty({ message: 'GEN_001' })
  @IsIn(Object.values(VitalMonitoringType), { each: true, message: 'GEN_001' })
  vital_monitoring_types?: VitalMonitoringType[];
}

export class CreateJobDto {
  @ValidateNested()
  @Type(() => CareReceiverDto)
  care_receiver!: CareReceiverDto;

  @IsIn(Object.values(City), { message: 'GEN_001' })
  city!: City;

  @IsNotEmpty({ message: 'GEN_001' })
  @IsString()
  area!: string;

  @IsOptional()
  @IsString()
  @MaxLength(2000, { message: 'GEN_001' })
  description?: string;

  // Duty Type fully determines the shift's timing (see DUTY_TYPE_TIMES in
  // jobs.service.ts) — admins pick one of the 3 fixed shifts, they don't
  // enter start/end times separately.
  @IsIn(Object.values(DutyType), { message: 'GEN_001' })
  duty_type!: DutyType;

  /** Ad-hoc duty only: its length in hours (1, 2, 4 or 8) and the time of day it starts ("HH:MM"). */
  @IsOptional()
  @IsIn(AdhocHours, { message: 'GEN_001' })
  adhoc_hours?: number;

  @IsOptional()
  @Matches(/^([01]\d|2[0-3]):[0-5]\d$/, { message: 'GEN_001' })
  adhoc_time?: string;

  @IsIn(Object.values(FrequencyOfCare), { message: 'GEN_001' })
  frequency_of_care!: FrequencyOfCare;

  // No longer asked for by any form: a new posting stores today's date as a
  // placeholder (the column is NOT NULL), an edit keeps the stored one, and a
  // client that still sends a date is honoured.
  @IsOptional()
  @IsDateString({}, { message: 'GEN_001' })
  start_date?: string;

  // Unit (₹/day vs ₹/month) follows frequency_of_care. Free text, not a
  // plain number — NurseNow's individual edit flow pre-fills this from the
  // admin-editable Rate Card, whose cells are free text (e.g. a range with
  // a note), not a clean integer. Admin's own job posting still just types
  // a number here, it's simply stored/sent as text now.
  @IsNotEmpty({ message: 'GEN_001' })
  @IsString({ message: 'GEN_001' })
  @MaxLength(500, { message: 'GEN_001' })
  salary_amount!: string;

  /** Empty array means "No Preference" — a deliberate, non-mandatory
   *  choice, same as individual/NurseNow postings (see
   *  create-individual-requirement.dto.ts and nursenow-app's Post/Edit
   *  Requirement screens) — kept identical here so admin's own create/edit
   *  form can represent and preserve exactly what a patient set, never
   *  forcing a language selection that wasn't actually chosen. Purely
   *  informational either way — never enforced as a caregiver-eligibility
   *  filter (see CLAUDE.md). */
  @IsArray({ message: 'GEN_001' })
  @IsIn(Object.values(Language), { each: true, message: 'GEN_001' })
  languages!: Language[];

  // "No preference" is simply omitting the field — NOT a magic string.
  @IsOptional()
  @IsIn([Gender.MALE, Gender.FEMALE], { message: 'GEN_001' })
  preferred_gender?: Gender;

  // "Others" is excluded here — it's a valid caregiver's own religion at
  // registration, but not offered as a job's stated preference.
  @IsOptional()
  @IsIn([Religion.HINDU, Religion.MUSLIM, Religion.CHRISTIAN], { message: 'GEN_001' })
  preferred_religion?: Religion;

  // Required — same as CreateIndividualRequirementDto. admin-web's job form
  // now always collects Duration Care is Needed too (Frequency of Care and
  // Salary are derived from it, same as nursenow-app), for both admin's own
  // postings and approving/editing a NurseNow individual's posting
  // (PATCH /admin/jobs/:id) — there's no longer a case where this is
  // omitted. jobs.care_duration itself stays nullable at the DB level only
  // because rows from before this requirement existed have it null.
  @IsIn(Object.values(CareDuration), { message: 'GEN_001' })
  care_duration!: CareDuration;
}
