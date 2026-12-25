export const resettableTargetRoles = new Set([
  "main_supervisor",
  "secondary_supervisor",
  "instructor",
]);

export const resetPasswordFailureCodes = {
  invalidVersion: "PASSWORD_CHANGED_SESSION_INVALIDATION_FAILED",
  profileVersionUpdate: "PASSWORD_CHANGED_SESSION_VERSION_UPDATE_FAILED",
  sessionRevocation: "PASSWORD_CHANGED_SESSION_REVOCATION_FAILED",
} as const;

export function isValidNewPassword(value: unknown): value is string {
  return typeof value === "string" && value.length >= 8 && value.length <= 256;
}

export function isActiveCallerProfile(value: unknown): value is {
  id: string;
  role: string;
  is_active: true;
  username: string;
} {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    return false;
  }
  const profile = value as Record<string, unknown>;
  return typeof profile.id === "string" && profile.id.length > 0 &&
    typeof profile.role === "string" && profile.role.length > 0 &&
    profile.is_active === true &&
    typeof profile.username === "string" && profile.username.length > 0;
}

export function canResetPassword(
  callerRole: string,
  targetRole: string,
  callerId: string,
  targetId: string,
): boolean {
  if (!callerId || !targetId || callerId === targetId) return false;
  if (callerRole === "admin") return resettableTargetRoles.has(targetRole);
  if (callerRole === "main_supervisor") {
    return targetRole === "secondary_supervisor" || targetRole === "instructor";
  }
  return false;
}

export function canCreateStaffAccount(
  callerRole: string,
  requestedRole: string,
): boolean {
  if (callerRole === "admin") {
    return requestedRole === "main_supervisor" ||
      requestedRole === "secondary_supervisor" ||
      requestedRole === "instructor";
  }
  if (callerRole === "main_supervisor") {
    return requestedRole === "secondary_supervisor" ||
      requestedRole === "instructor";
  }
  return false;
}
