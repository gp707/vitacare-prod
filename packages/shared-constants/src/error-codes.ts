export interface ErrorCatalogEntry {
  status: number;
  message: string;
}

export const ErrorCatalog: Record<string, ErrorCatalogEntry> = {
  // Authentication errors
  AUTH_001: { status: 409, message: 'Phone number is already registered' },
  AUTH_002: { status: 404, message: 'No account found with this phone number' },
  AUTH_003: { status: 401, message: 'Invalid email or password' },
  AUTH_004: { status: 401, message: 'Account is deactivated' },
  AUTH_005: { status: 401, message: 'Invalid or expired token' },
  AUTH_006: { status: 401, message: 'Invalid refresh token' },
  AUTH_007: { status: 403, message: 'Insufficient permissions' },
  AUTH_008: { status: 401, message: 'Invalid code' },
  AUTH_009: { status: 400, message: 'A login code is required' },
  AUTH_010: { status: 400, message: 'Phone verification is required' },
  AUTH_011: { status: 401, message: 'Invalid or expired phone verification' },
  AUTH_012: { status: 401, message: 'Invalid or expired OTP' },
  AUTH_013: { status: 429, message: 'Too many incorrect attempts — request a new code' },
  AUTH_014: { status: 500, message: 'SMS provider is unavailable — please try again shortly' },
  AUTH_015: { status: 401, message: 'Current password is incorrect' },
  AUTH_016: { status: 409, message: 'This phone number is already registered under a different account type' },
  AUTH_018: { status: 403, message: 'Your account has read-only access and cannot do this' },
  AUTH_017: { status: 429, message: 'Too many wrong PINs — please wait a few minutes and try again' },

  // Profile errors
  PROFILE_001: { status: 400, message: 'Full name is required' },
  PROFILE_003: { status: 400, message: 'Invalid gender value' },
  PROFILE_004: { status: 400, message: 'Age must be between 18 and 65' },
  PROFILE_005: { status: 400, message: 'At least one language is required' },
  PROFILE_006: { status: 400, message: 'Invalid language value' },
  PROFILE_007: { status: 400, message: 'Invalid phone number format' },
  PROFILE_009: { status: 400, message: 'Terms and conditions must be accepted' },
  PROFILE_010: { status: 400, message: 'Invalid religion value' },
  PROFILE_016: { status: 400, message: 'Code must be exactly 4 digits' },
  PROFILE_018: { status: 400, message: 'Invalid qualification value' },
  PROFILE_019: { status: 404, message: 'Caregiver profile not found' },
  PROFILE_020: {
    status: 400,
    message: 'Name must contain only alphabetic characters and spaces',
  },
  PROFILE_021: { status: 400, message: 'FCM token is required' },
  PROFILE_022: { status: 400, message: 'Name must be 24 characters or fewer' },
  PROFILE_023: {
    status: 403,
    message: 'Documents cannot be changed after approval. Please contact support if you need to update one.',
  },

  // Upload errors
  UPLOAD_001: { status: 400, message: 'File is required' },
  UPLOAD_002: { status: 400, message: 'File size exceeds 10MB limit' },
  UPLOAD_003: { status: 400, message: 'Maximum 3 additional documents allowed' },
  UPLOAD_004: {
    status: 400,
    message: 'Invalid document_type. Must be: qualification, aadhaar, or other',
  },
  UPLOAD_005: { status: 500, message: 'File upload failed. Please try again.' },
  UPLOAD_006: { status: 404, message: 'Document version not found' },
  UPLOAD_007: { status: 400, message: 'Cannot delete the current version of a document' },

  // Admin errors
  ADMIN_001: { status: 400, message: 'Invalid status transition' },
  ADMIN_003: { status: 409, message: 'Admin with this email already exists' },
  ADMIN_004: { status: 404, message: 'Admin user not found' },
  ADMIN_005: { status: 400, message: 'Cannot deactivate your own account' },
  ADMIN_006: { status: 400, message: 'Cannot deactivate a super admin' },
  ADMIN_007: { status: 400, message: 'Rejection message must be under 1000 characters' },
  ADMIN_008: { status: 400, message: 'Invalid code format. Must be exactly 4 digits.' },
  ADMIN_009: {
    status: 409,
    message: 'This phone number is already registered to another account',
  },
  ADMIN_010: { status: 400, message: 'Invalid phone number format' },
  ADMIN_011: { status: 400, message: 'No pending edits to acknowledge' },
  ADMIN_012: { status: 400, message: 'Cannot change your own role' },
  ADMIN_013: { status: 400, message: 'Cannot demote the last super admin' },
  ADMIN_014: { status: 400, message: 'Cannot deactivate or delete the last active super admin' },
  ADMIN_015: { status: 400, message: 'Cannot delete your own account' },

  // Job errors
  JOB_001: { status: 403, message: 'Cannot apply to jobs until your profile is verified' },
  JOB_002: { status: 400, message: 'Job is closed and no longer accepting applications' },
  JOB_004: { status: 400, message: 'Invalid application status value' },
  JOB_005: { status: 400, message: 'Cannot send a reminder for a closed job' },
  JOB_006: { status: 404, message: 'Application not found' },
  JOB_007: { status: 400, message: 'Application has already been decided' },
  JOB_008: { status: 400, message: 'No active accepted application found for this job' },
  JOB_009: { status: 400, message: 'You already have a requirement in progress' },
  JOB_010: { status: 403, message: 'Your account is blocked from posting new requirements' },
  JOB_011: { status: 400, message: 'Only a pending-review requirement can be rejected' },
  JOB_012: { status: 400, message: 'A reason is required when declining an applicant' },
  JOB_014: { status: 400, message: 'This requirement cannot be edited while it has an active application' },
  JOB_015: { status: 400, message: 'This requirement has already been rejected or cancelled' },
  JOB_016: { status: 400, message: 'Another applicant is already accepted for this job' },
  JOB_017: { status: 400, message: 'Only a cancelled requirement can be reactivated' },
  JOB_018: { status: 400, message: 'Too many items selected for bulk delete — narrow your search first' },
  JOB_019: { status: 400, message: 'Only a pending-review requirement can be approved' },
  JOB_020: { status: 400, message: 'Invalid close reason value' },
  JOB_021: { status: 400, message: 'Already pending review' },
  JOB_022: { status: 400, message: 'The agreed salary and start date can only be set for an accepted caregiver' },
  JOB_023: { status: 400, message: 'The cycle start date cannot be more than a month in the past' },
  JOB_024: { status: 400, message: 'Set the agreed salary and start date first' },
  JOB_025: { status: 400, message: 'Leave can only be marked within the current salary cycle' },
  JOB_026: { status: 400, message: 'Salary is already paused' },
  JOB_027: { status: 400, message: 'Salary is not paused' },
  JOB_028: { status: 400, message: 'That day is not marked as leave' },
  JOB_029: { status: 400, message: 'This requirement was already permanently cancelled' },
  JOB_030: { status: 400, message: 'Only a requirement with an accepted caregiver can be permanently cancelled' },
  JOB_031: { status: 400, message: 'This requirement is already live' },
  JOB_032: { status: 400, message: 'You are already accepted on this job' },
  JOB_036: { status: 400, message: 'This was rejected, not closed. Edit it and save to approve it instead.' },
  JOB_037: { status: 400, message: 'Only a closed job can be reopened' },
  JOB_033: { status: 400, message: 'That salary cycle has not ended yet, or does not exist' },
  JOB_034: { status: 400, message: 'That salary cycle is already marked as paid' },
  JOB_035: { status: 400, message: 'The payment date cannot be in the future or before the cycle starts' },

  // Admin push notification errors
  PUSH_001: { status: 400, message: 'This notification has already been sent, failed, or cancelled' },

  // Support ticket errors
  TICKET_001: { status: 400, message: 'This ticket has already been resolved' },

  // Feedback errors
  FEEDBACK_001: { status: 400, message: 'You can leave feedback once the work has started' },
  FEEDBACK_002: { status: 400, message: 'You have already left feedback for this job' },
  FEEDBACK_003: { status: 400, message: 'There is no feedback of yours to change yet' },

  // Rate card errors
  RATE_001: { status: 400, message: 'Rate card must have exactly 3 rows and 3 columns of text' },
  SCOPE_001: { status: 400, message: 'Each scope of work tier must have at least one non-empty bullet' },
  DUTY_001: { status: 400, message: 'Each duty requirements list must have at least one non-empty bullet' },

  // General errors
  GEN_001: { status: 400, message: 'Invalid request body' },
  GEN_002: { status: 404, message: 'Resource not found' },
  GEN_003: { status: 500, message: 'Internal server error' },
  GEN_004: { status: 429, message: 'Too many requests' },
  GEN_005: { status: 400, message: 'Invalid pagination parameters' },
};

export type ErrorCode = keyof typeof ErrorCatalog;
