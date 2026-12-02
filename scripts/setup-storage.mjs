const baseUrl = process.env.SUPABASE_URL?.replace(/\/$/, "");
const serviceRoleKey = process.env.SUPABASE_SERVICE_ROLE_KEY;

if (!baseUrl || !serviceRoleKey) {
  console.error("Set SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY before setting up Storage.");
  process.exit(1);
}

const buckets = ["avatars", "kyc"];

for (const name of buckets) {
  const response = await fetch(`${baseUrl}/storage/v1/bucket`, {
    method: "POST",
    headers: {
      apikey: serviceRoleKey,
      Authorization: `Bearer ${serviceRoleKey}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ name, public: false }),
  });

  if (response.ok) {
    console.log(`Created private Storage bucket: ${name}`);
    continue;
  }

  const message = await response.text();
  if (response.status === 409 || /already exists/i.test(message)) {
    console.log(`Private Storage bucket already exists: ${name}`);
    continue;
  }

  console.error(`Could not create the ${name} bucket (HTTP ${response.status}).`);
  process.exitCode = 1;
}