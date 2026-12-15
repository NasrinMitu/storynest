// Fails closed: with no ADMIN_EMAIL set, nobody is an admin.
export function isAdminUser(user) {
  const admin = process.env.ADMIN_EMAIL?.trim().toLowerCase();
  return Boolean(admin && user?.email && user.email.toLowerCase() === admin);
}
