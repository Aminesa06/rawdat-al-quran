import {
  canCreateStaffAccount,
  canResetPassword,
  isActiveCallerProfile,
  isValidNewPassword,
  resetPasswordFailureCodes,
} from "./policy.ts";

function expectTrue(value: boolean, label: string) {
  if (!value) throw new Error(`Expected true: ${label}`);
}

function expectFalse(value: boolean, label: string) {
  if (value) throw new Error(`Expected false: ${label}`);
}

Deno.test("reset password permission matrix", () => {
  const roles = [
    "admin",
    "main_supervisor",
    "secondary_supervisor",
    "instructor",
  ];
  for (const callerRole of roles) {
    for (const targetRole of roles) {
      const expected = callerRole === "admin"
        ? ["main_supervisor", "secondary_supervisor", "instructor"].includes(
          targetRole,
        )
        : callerRole === "main_supervisor"
        ? ["secondary_supervisor", "instructor"].includes(targetRole)
        : false;
      const label = `${callerRole} -> ${targetRole}`;
      if (expected) {
        expectTrue(
          canResetPassword(callerRole, targetRole, "caller", "target"),
          label,
        );
      } else {
        expectFalse(
          canResetPassword(callerRole, targetRole, "caller", "target"),
          label,
        );
      }
    }
  }
  expectFalse(
    canResetPassword("admin", "main_supervisor", "same-id", "same-id"),
    "admin cannot reset own password",
  );
  expectFalse(
    canResetPassword("main_supervisor", "instructor", "same-id", "same-id"),
    "main cannot reset own password",
  );
});

Deno.test("inactive or malformed caller profiles are rejected", () => {
  expectTrue(
    isActiveCallerProfile({
      id: "caller",
      role: "admin",
      is_active: true,
      username: "admin",
    }),
    "active caller profile",
  );
  expectFalse(
    isActiveCallerProfile({
      id: "caller",
      role: "admin",
      is_active: false,
      username: "admin",
    }),
    "inactive caller profile",
  );
  expectFalse(isActiveCallerProfile(null), "missing caller profile");
  expectFalse(
    isActiveCallerProfile({ id: "caller", role: "admin", is_active: true }),
    "caller profile without username",
  );
});

Deno.test("new password validation rejects short and invalid values", () => {
  expectFalse(isValidNewPassword("1234567"), "seven characters");
  expectTrue(isValidNewPassword("12345678"), "eight characters");
  expectFalse(isValidNewPassword(null), "null password");
  expectFalse(isValidNewPassword(12345678), "non-string password");
  expectFalse(isValidNewPassword("a".repeat(257)), "password over max length");
});

Deno.test("session invalidation failures use explicit password-changed codes", () => {
  expectTrue(
    resetPasswordFailureCodes.invalidVersion.startsWith("PASSWORD_CHANGED_"),
    "invalid version failure code",
  );
  expectTrue(
    resetPasswordFailureCodes.profileVersionUpdate.startsWith(
      "PASSWORD_CHANGED_",
    ),
    "profile update failure code",
  );
  expectTrue(
    resetPasswordFailureCodes.sessionRevocation ===
      "PASSWORD_CHANGED_SESSION_REVOCATION_FAILED",
    "session revocation failure code",
  );
});

Deno.test("create action keeps main supervisor scope narrow", () => {
  expectTrue(
    canCreateStaffAccount("admin", "main_supervisor"),
    "admin -> main",
  );
  expectTrue(
    canCreateStaffAccount("admin", "secondary_supervisor"),
    "admin -> secondary",
  );
  expectTrue(
    canCreateStaffAccount("admin", "instructor"),
    "admin -> instructor",
  );
  expectTrue(
    canCreateStaffAccount("main_supervisor", "secondary_supervisor"),
    "main -> secondary",
  );
  expectTrue(
    canCreateStaffAccount("main_supervisor", "instructor"),
    "main -> instructor",
  );
  expectFalse(
    canCreateStaffAccount("main_supervisor", "main_supervisor"),
    "main -> main",
  );
  expectFalse(
    canCreateStaffAccount("main_supervisor", "admin"),
    "main -> admin",
  );
});
