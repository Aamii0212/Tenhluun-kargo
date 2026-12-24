import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const json = (body: unknown, status = 200) =>
    new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  let createdUserId: string | null = null;
  try {
    const url = Deno.env.get("SUPABASE_URL")!;
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const authHeader = req.headers.get("Authorization") || "";
    if (!authHeader.startsWith("Bearer ")) return json({ error: "Админ эрхээр нэвтэрнэ үү." }, 401);

    const caller = createClient(url, anonKey, { global: { headers: { Authorization: authHeader } } });
    const { data: userData, error: userError } = await caller.auth.getUser();
    if (userError || !userData.user) return json({ error: "Нэвтрэх эрх баталгаажаагүй." }, 401);

    const { data: profile, error: profileError } = await caller
      .from("profiles").select("role").eq("id", userData.user.id).maybeSingle();
    if (profileError || profile?.role !== "admin") return json({ error: "Зөвхөн админ ажилтан бүртгэнэ." }, 403);

    const body = await req.json();
    const username = String(body.username || "").trim().toLowerCase();
    const password = String(body.password || "");
    const fullName = String(body.full_name || "").trim();
    const phone = String(body.phone || "").replace(/\\D/g, "");
    const branchId = String(body.branch_id || "").trim();
    if (!/^[a-z0-9-]{2,40}$/.test(username)) return json({ error: "Ажилтны нэрээс нэвтрэх нэр үүсгэж чадсангүй." }, 400);
    if (password.length !== 8 || phone.length !== 8 || password !== phone) return json({ error: "Нууц үг нь 8 оронтой утасны дугаартай ижил байх ёстой." }, 400);
    if (!fullName || !branchId) return json({ error: "Ажилтны нэр болон ажиллах салбарыг оруулна уу." }, 400);

    const admin = createClient(url, serviceKey, { auth: { autoRefreshToken: false, persistSession: false } });
    const email = username + "@tenhluun.invalid";
    const { data: created, error: createError } = await admin.auth.admin.createUser({
      email,
      password,
      email_confirm: true,
      user_metadata: { full_name: fullName, phone, account_type: "employee" },
    });
    if (createError || !created.user) return json({ error: createError?.message || "Ажилтны эрх үүссэнгүй." }, 400);
    createdUserId = created.user.id;

    const { error: profileUpsertError } = await admin.from("profiles")
      .upsert({ id: createdUserId, role: "employee" }, { onConflict: "id" });
    if (profileUpsertError) throw new Error("Ажилтны эрх тохируулахад алдаа гарлаа: " + profileUpsertError.message);

    const { error: branchError } = await admin.rpc("admin_assign_employee_branch", {
      p_employee_email: email,
      p_branch_id: branchId,
    });
    if (branchError) throw new Error("Салбар онооход алдаа гарлаа: " + branchError.message);

    const { error: detailsError } = await admin.from("employee_branch_access")
      .update({ employee_name: fullName, employee_phone: phone })
      .eq("employee_id", createdUserId);
    if (detailsError) throw new Error("Ажилтны нэр, утас хадгалахад алдаа гарлаа: " + detailsError.message);

    return json({
      success: true,
      user_id: createdUserId,
      message: "✓ " + fullName + " ажилтнаар бүртгэгдлээ. Нэвтрэх нэр: ажилтны нэр · Нууц үг: утасны дугаар.",
    });
  } catch (error) {
    if (createdUserId) {
      try {
        const url = Deno.env.get("SUPABASE_URL")!;
        const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
        const admin = createClient(url, serviceKey, { auth: { autoRefreshToken: false, persistSession: false } });
        await admin.auth.admin.deleteUser(createdUserId);
      } catch (_) {}
    }
    return json({ error: error instanceof Error ? error.message : "Тодорхойгүй алдаа" }, 500);
  }
});
