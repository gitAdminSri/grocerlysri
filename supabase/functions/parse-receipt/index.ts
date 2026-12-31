import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

interface ParsedLineItem {
  raw_text: string;
  quantity: number;
  unit_size: number | null;
  unit: string | null;
  line_total: number;
  is_promo?: boolean;
}

interface ParsedReceipt {
  store_name: string | null;
  branch_name: string | null;
  zip_code: string | null;
  purchased_at: string | null; // YYYY-MM-DD
  subtotal: number | null;
  tax_amount: number | null;
  total_amount: number;
  items: ParsedLineItem[];
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const authHeader = req.headers.get("Authorization");
    if (!authHeader) {
      return new Response(JSON.stringify({ error: "Missing Authorization header" }), {
        status: 401,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const geminiApiKey = Deno.env.get("GEMINI_API_KEY")!;

    // Verify caller identity using their JWT
    const userClient = createClient(supabaseUrl, Deno.env.get("SUPABASE_ANON_KEY")!, {
      global: { headers: { Authorization: authHeader } },
    });
    const { data: { user }, error: userError } = await userClient.auth.getUser();
    if (userError || !user) {
      return new Response(JSON.stringify({ error: "Unauthorized" }), {
        status: 401,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const { storage_path, store_id } = await req.json();
    if (typeof storage_path !== "string" || storage_path.trim().length === 0) {
      return new Response(JSON.stringify({ error: "storage_path is required" }), {
        status: 400,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const pathSegments = storage_path.split("/");
    if (
      storage_path.startsWith("/") ||
      pathSegments.includes("..") ||
      !storage_path.startsWith(`${user.id}/`)
    ) {
      return new Response(JSON.stringify({ error: "Forbidden: invalid storage_path" }), {
        status: 403,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const admin = createClient(supabaseUrl, serviceRoleKey);

    // 1. Download receipt image from private bucket
    const { data: fileBlob, error: downloadError } = await admin.storage
      .from("grocerlysri-receipts")
      .download(storage_path);

    if (downloadError || !fileBlob) {
      throw new Error(`Failed to download receipt: ${downloadError?.message}`);
    }

    const bytes = new Uint8Array(await fileBlob.arrayBuffer());
    const mimeType = fileBlob.type || "image/jpeg";

    let binary = "";
    const chunkSize = 0x8000; // 32KB
    for (let i = 0; i < bytes.length; i += chunkSize) {
      const chunk = bytes.subarray(i, i + chunkSize);
      binary += String.fromCharCode.apply(null, chunk as unknown as number[]);
    }
    const base64Image = btoa(binary);

    // 2. Ask Gemini for strict JSON receipt extraction
    const prompt = `Extract grocery receipt data as JSON only.
Schema:
{
  "store_name": string | null,
  "branch_name": string | null,
  "zip_code": string | null,
  "purchased_at": "YYYY-MM-DD" | null,
  "subtotal": number | null,
  "tax_amount": number | null,
  "total_amount": number,
  "items": [
    {
      "raw_text": string,
      "quantity": number,
      "unit_size": number | null,
      "unit": "oz" | "lb" | "count" | "gal" | "l" | null,
      "line_total": number,
      "is_promo": boolean
    }
  ]
}
Rules: Use exact abbreviated item text as printed. Exclude tax/subtotal/payment lines from items.`;

    const geminiRes = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent?key=${geminiApiKey}`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          contents: [{
            parts: [
              { text: prompt },
              { inline_data: { mime_type: mimeType, data: base64Image } },
            ],
          }],
          generationConfig: { response_mime_type: "application/json" },
        }),
      },
    );

    if (!geminiRes.ok) {
      throw new Error(`Vision API error: ${await geminiRes.text()}`);
    }

    const geminiJson = await geminiRes.json();
    const rawText = geminiJson.candidates?.[0]?.content?.parts?.[0]?.text ?? "{}";
    const parsed: ParsedReceipt = JSON.parse(rawText);

    // 3. Resolve store_id (use passed ID or create/match by name + zip)
    let resolvedStoreId: string | null = store_id ?? null;
    if (!resolvedStoreId && parsed.store_name) {
      const zip = parsed.zip_code ?? "00000";
      const { data: existingStore } = await admin
        .from("stores")
        .select("id")
        .ilike("name", parsed.store_name)
        .eq("zip_code", zip)
        .maybeSingle();

      if (existingStore) {
        resolvedStoreId = existingStore.id;
      } else {
        const { data: newStore } = await admin
          .from("stores")
          .insert({
            name: parsed.store_name,
            branch_name: parsed.branch_name,
            zip_code: zip,
          })
          .select("id")
          .single();
        resolvedStoreId = newStore?.id ?? null;
      }
    }

    // 4. Insert receipt header
    const { data: receipt, error: receiptError } = await admin
      .from("receipts")
      .insert({
        user_id: user.id,
        store_id: resolvedStoreId,
        purchased_at: parsed.purchased_at ?? new Date().toISOString().slice(0, 10),
        subtotal: parsed.subtotal,
        tax_amount: parsed.tax_amount ?? 0,
        total_amount: parsed.total_amount ?? 0,
        image_url: storage_path,
        ocr_status: "parsed",
      })
      .select("id")
      .single();

    if (receiptError || !receipt) {
      throw new Error(`Receipt insert failed: ${receiptError?.message}`);
    }

    // 5. Match aliases & insert receipt_items + price_observations
    const aliasMap = new Map<string, { canonical_product_id: string; default_unit_size: number | null }>();
    if (resolvedStoreId) {
      const { data: aliases } = await admin
        .from("product_aliases")
        .select("raw_receipt_text, canonical_product_id, default_unit_size")
        .eq("store_id", resolvedStoreId);

      for (const a of aliases ?? []) {
        aliasMap.set(a.raw_receipt_text.trim().toUpperCase(), a);
      }
    }

    const itemsToInsert = [];
    const observationsToInsert = [];

    for (const item of parsed.items ?? []) {
      const key = item.raw_text.trim().toUpperCase();
      const alias = aliasMap.get(key);
      const qty = item.quantity > 0 ? item.quantity : 1;
      const unitSize = item.unit_size ?? alias?.default_unit_size ?? null;
      const unitPrice =
        unitSize && unitSize > 0
          ? Number((item.line_total / (qty * unitSize)).toFixed(4))
          : Number((item.line_total / qty).toFixed(4));

      itemsToInsert.push({
        receipt_id: receipt.id,
        raw_text: item.raw_text,
        canonical_product_id: alias?.canonical_product_id ?? null,
        quantity: qty,
        unit_size: unitSize,
        line_total: item.line_total,
        unit_price: unitPrice,
      });

      if (alias?.canonical_product_id && resolvedStoreId) {
        observationsToInsert.push({
          canonical_product_id: alias.canonical_product_id,
          store_id: resolvedStoreId,
          unit_price: unitPrice,
          source: "receipt",
          source_receipt_id: receipt.id,
          is_promo: Boolean(item.is_promo),
        });
      }
    }

    if (itemsToInsert.length > 0) {
      await admin.from("receipt_items").insert(itemsToInsert);
    }
    if (observationsToInsert.length > 0) {
      await admin.from("price_observations").insert(observationsToInsert);
    }

    return new Response(
      JSON.stringify({
        receipt_id: receipt.id,
        store_id: resolvedStoreId,
        parsed_items: itemsToInsert.length,
        matched_aliases: observationsToInsert.length,
      }),
      { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  } catch (err) {
    return new Response(JSON.stringify({ error: String(err) }), {
      status: 500,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }
});