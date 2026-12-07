// University profile: the Admission requirements and International and
// exchange sections, written by researchers one point per line.
// Run with: npm run test:unit
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { bulletsFrom } from "./format.ts";
import { localize } from "../i18n/localize.ts";

const read = (path: string) => readFileSync(new URL(path, import.meta.url), "utf8");
const page = read("../app/[locale]/universities/[slug]/page.tsx");
const data = read("./data/public.ts");
const messages = (lang: string) => JSON.parse(read(`../messages/${lang}.json`));
const between = (source: string, from: string, to: string) =>
  source.slice(source.indexOf(from), source.indexOf(to, source.indexOf(from)));
const requirementsSection = between(page, 'title={t("requirements")}', "</Accordion>");
const internationalSection = between(page, 'title={t("international")}', "</Accordion>");

test("one line is one bullet, in the order written", () => {
  assert.deepEqual(bulletsFrom("FSc with 60%\nDomicile certificate\nCNIC or B-form"), [
    "FSc with 60%",
    "Domicile certificate",
    "CNIC or B-form",
  ]);
});

test("blank lines, Windows line breaks and surrounding spaces are dropped", () => {
  assert.deepEqual(bulletsFrom("  First  \r\n\r\n\n   \nSecond\r\n"), ["First", "Second"]);
});

test("a typed dash, bullet or number is removed, since the list draws its own", () => {
  assert.deepEqual(bulletsFrom("- One\n• Two\n3. Three\n4) Four"), ["One", "Two", "Three", "Four"]);
});

test("empty or missing text gives no bullets, so the placeholder shows", () => {
  assert.deepEqual(bulletsFrom(null), []);
  assert.deepEqual(bulletsFrom(""), []);
  assert.deepEqual(bulletsFrom("\n  \n"), []);
});

test("markup stays as plain text", () => {
  assert.deepEqual(bulletsFrom('<b>Bold</b>\n<script>alert("x")</script>'), [
    "<b>Bold</b>",
    '<script>alert("x")</script>',
  ]);
  assert.ok(!page.includes("dangerouslySetInnerHTML"), "the page never renders text as HTML");
  const list = between(page, "function PointList", "\n}\n");
  assert.match(list, /<li key=\{`\$\{i\}-\$\{point\}`\}>\{point\}<\/li>/);
});

test("Admission requirements: the researcher's points, else the programmes, else the placeholder", () => {
  assert.match(page, /const admissionPoints = bulletsFrom\(u\.admission_requirements\);/);
  assert.match(
    requirementsSection,
    /<PointList points=\{admissionPoints\} \{\.\.\.englishAttrs\(u, "admission_requirements"\)\} \/>/,
  );
  assert.match(requirementsSection, /<EnglishNote row=\{u\} fields=\{\["admission_requirements"\]\} \/>/);
  assert.match(requirementsSection, /<RequirementRow /);
  assert.match(
    requirementsSection,
    /admissionPoints\.length === 0 && <p[^>]*>\{t\("noRequirements"\)\}<\/p>/,
  );
});

test("International and exchange: the researcher's points, else the placeholder", () => {
  assert.match(page, /const internationalPoints = bulletsFrom\(u\.international_exchange\);/);
  assert.match(
    internationalSection,
    /internationalPoints\.length > 0 \?[\s\S]*<PointList points=\{internationalPoints\} \{\.\.\.englishAttrs\(u, "international_exchange"\)\} \/>[\s\S]*\) : \(\s*<p[^>]*>\{t\("noInternational"\)\}<\/p>/,
  );
  assert.match(internationalSection, /<EnglishNote row=\{u\} fields=\{\["international_exchange"\]\} \/>/);
});

test("the Urdu page loads both Urdu columns", () => {
  const urdu = between(data, "const UNIVERSITY_URDU = [", "] as const;");
  assert.match(urdu, /"admission_requirements"/);
  assert.match(urdu, /"international_exchange"/);
});

test("on the Urdu page, filled-in Urdu is used; otherwise the English, marked for the note", () => {
  const fields = ["admission_requirements", "international_exchange"] as const;
  const row = localize(
    {
      admission_requirements: "FSc with 60%",
      admission_requirements_ur: "ایف ایس سی 60 فیصد",
      international_exchange: "Exchange with partners",
      international_exchange_ur: null as string | null,
    },
    fields,
  );
  assert.deepEqual(bulletsFrom(row.admission_requirements), ["ایف ایس سی 60 فیصد"]);
  assert.deepEqual(bulletsFrom(row.international_exchange), ["Exchange with partners"]);
  assert.deepEqual(row.english, ["international_exchange"]);
});

test("both languages have the section titles and placeholders", () => {
  for (const lang of ["en", "ur"]) {
    const u = messages(lang).university;
    for (const key of ["requirements", "noRequirements", "international", "noInternational"])
      assert.ok(u[key]?.trim(), `${lang}: university.${key}`);
  }
  assert.ok(messages("ur").common.availableInEnglish?.trim());
});
