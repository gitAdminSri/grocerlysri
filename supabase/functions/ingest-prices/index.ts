import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

interface NormalizedPriceItem {
  raw_name: string;
  canonical_name?: string;
  unit_price: number;
  standard_unit?: string;
  is_promo?: boolean;
  valid_until?: string;
}

interface IngestRequest {
  source_type: "store_api" | "weekly_flyer";
  store_id: string;
  zip_code: string;
  source_url?: string;
  items?: NormalizedPriceItem[];
  flyer_base64?: string;
  mime_type?: string;
}

async function extractFlyerItemsWithGemini(
  base64Data: string,
  mimeType: string,
  geminiApiKey: string,
): Promise<NormalizedPriceItem[]> {
  const endpoint =
    `https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent?key=${geminiApiKey}`;

  const prompt =
    `Extract all grocery items and their prices from this weekly store flyer.
Return ONLY a JSON array of objects with fields:
- raw_name (string)
- canonical_name (string, normalized generic product name)
- unit_price (number, price per standard unit or item)
- standard_unit (string: one of 'oz', 'lb', 'count', 'gal', 'l')
- is_promo (boolean, true if sale/promo price)
- valid_until (ISO-8601 date string or null)`;

  const resp = await fetch(endpoint, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      contents: [
        {
          parts: [
            { text: prompt },
            { inline_data: { mime_type: mimeType, data: base64Data } },
          ],
        },
      ],
      generationConfig: {
        responseMimeType: "application/json",
      },
    }),
  });

  if (!resp.ok) {
    const errText = await resp.text();
    throw new Error(`Gemini flyer OCR failed (${resp.status}): ${errText}`);
  }

  const data = await resp.json();
  const text = data?.candidates?.[0]?.content?.parts?.[0]?.text ?? "[]";
  const parsed = JSON.parse(text);
  return Array.isArray(parsed) ? parsed : [];
}

serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const geminiKey = Deno.env.get("GEMINI_API_KEY") ?? "";

  if (!supabaseUrl || !serviceKey) {
    return new Response(
      JSON.stringify({ error: "Missing Supabase environment variables" }),
      { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }

  const supabase = createClient(supabaseUrl, serviceKey);
  let runId: string | null = null;

  try {
    const body: IngestRequest = await req.json();
    const { source_type, store_id, zip_code, source_url } = body;

    if (!source_type || !store_id || !zip_code) {
      return new Response(
        JSON.stringify({ error: "source_type, store_id, and zip_code are required" }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    const { data: runRow, error: runErr } = await supabase
      .from("pricing_ingestion_runs")
      .insert({
        source_type,
        store_id,
        zip_code,
        status: "running",
      })
      .select("id")
      .single();

    if (runErr) throw runErr;
    runId = runRow.id;

    let items: NormalizedPriceItem[] = [];
    if (source_type === "store_api") {
      items = body.items ?? [];
    } else if (source_type === "weekly_flyer") {
      if (!body.flyer_base64 || !body.mime_type) {
        throw new Error("flyer_base64 and mime_type are required for weekly_flyer");
      }
      if (!geminiKey) {
        throw new Error("GEMINI_API_KEY is required for weekly_flyer OCR");
      }
      items = await extractFlyerItemsWithGemini(
        body.flyer_base64,
        body.mime_type,
        geminiKey,
      );
    }

    let ingested = 0;
    for (const item of items) {
      if (!item.raw_name || typeof item.unit_price !== "number" || item.unit_price <= 0) {
        continue;
      }

      // 1. Resolve canonical_product_id via product_aliases or canonical_products
      let canonicalId: string | null = null;

      const { data: alias } = await supabase
        .from("product_aliases")
        .select("canonical_product_id")
        .eq("store_id", store_id)
        .eq("raw_receipt_text", item.raw_name)
        .maybeSingle();

      if (alias?.canonical_product_id) {
        canonicalId = alias.canonical_product_id;
      } else {
        const targetName = (item.canonical_name ?? item.raw_name).trim();
        const { data: existingProd } = await supabase
          .from("canonical_products")
          .select("id")
          .ilike("name", targetName)
          .maybeSingle();

        if (existingProd?.id) {
          canonicalId = existingProd.id;
        } else {
          const { data: createdProd, error: prodErr } = await supabase
            .from("canonical_products")
            .insert({
              name: targetName,
              standard_unit: item.standard_unit ?? "count",
            })
            .select("id")
            .single();
          if (prodErr) throw prodErr;
          canonicalId = createdProd.id;
        }
      }

      // 2. Insert ZIP-scoped price_observation with source attribution
      const { error: obsErr } = await supabase.from("price_observations").insert({
        canonical_product_id: canonicalId,
        store_id,
        zip_code,
        unit_price: item.unit_price,
        source: source_type,
        is_promo: item.is_promo ?? (source_type === "weekly_flyer"),
        valid_until: item.valid_until ?? null,
        source_metadata: {
          raw_name: item.raw_name,
          source_url: source_url ?? null,
          ingestion_run_id: runId,
        },
      });

      if (obsErr) throw obsErr;
      ingested++;
    }

    await supabase
      .from("pricing_ingestion_runs")
      .update({
        status: "completed",
        items_ingested: ingested,
        completed_at: new Date().toISOString(),
      })
      .eq("id", runId);

    return new Response(
      JSON.stringify({ run_id: runId, status: "completed", items_ingested: ingested }),
      { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    if (runId) {
      await supabase
        .from("pricing_ingestion_runs")
        .update({
          status: "failed",
          error_message: message,
          completed_at: new Date().toISOString(),
        })
        .eq("id", runId);
    }
    return new Response(
      JSON.stringify({ error: message, run_id: runId }),
      { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }
});
