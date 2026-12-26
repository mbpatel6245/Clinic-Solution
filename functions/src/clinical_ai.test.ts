import {test} from "node:test";
import assert from "node:assert/strict";
import {createClinicalAiHandler, parseAiInput, validateAiDraft} from "./clinical_ai.js";

const input = {clinicId:"demo",task:"lab_text",text:"Glucose 95 mg/dL (70-100)"} as const;
test("AI is disabled before quota or provider access and requires authentication",async()=>{
  let calls=0;
  const run=createClinicalAiHandler({enabled:()=>false,authorize:async()=>{calls++;return true;},reserve:async()=>{calls++;},generate:async()=>{calls++;return {};}});
  await assert.rejects(run(undefined,input),{code:"unauthenticated"});
  await assert.rejects(run("doctor",input),{code:"failed-precondition"});
  assert.equal(calls,0);
});
test("unauthorized clinic and exhausted quota never invoke the model",async()=>{
  let calls=0;
  const deps={enabled:()=>true,authorize:async()=>false,reserve:async()=>{},generate:async()=>{calls++;return {};}};
  await assert.rejects(createClinicalAiHandler(deps)("staff",input),{code:"permission-denied"});
  await assert.rejects(createClinicalAiHandler({...deps,authorize:async()=>true,reserve:async()=>{throw new Error("quota");}})("doctor",input),/quota/);
  assert.equal(calls,0);
});
test("credits come back when the model fails or returns an unusable draft",async()=>{
  let released=0;
  const deps={enabled:()=>true,authorize:async()=>true,reserve:async()=>async()=>{released++;}};
  await assert.rejects(createClinicalAiHandler({...deps,generate:async()=>{throw new Error("down");}})("doctor",input),/down/);
  await assert.rejects(createClinicalAiHandler({...deps,generate:async()=>({observations:"nope"})})("doctor",input));
  assert.equal(released,2);
});
test("AI validates task, path, text size and translation language",()=>{
  for(const invalid of [{...input,clinicId:"../clinic"},{...input,text:"x".repeat(20001)},{...input,task:"diagnose"},{...input,task:"translation",language:"invalid"}]) assert.throws(()=>parseAiInput(invalid),{code:"invalid-argument"});
});
test("lab extraction requires source evidence, numeric values and preserves units",()=>{
  const row={analyte:"Glucose",value:95,unit:"mg/dL",evidence:input.text,lower:70,upper:100};
  const draft=validateAiDraft(input,{observations:[row]});
  assert.equal(draft.reviewRequired,true);
  assert.equal(draft.observations?.[0].unit,"mg/dL");
  for(const bad of [{...row,evidence:"invented"},{...row,value:99},{...row,value:Infinity},{...row,lower:200}]) assert.throws(()=>validateAiDraft(input,{observations:[bad]}),{code:"data-loss"});
});
test("translations that change numeric instructions are rejected",()=>{
  const source={...input,task:"translation",language:"hi",text:"Review in 5 days. 1-0-1"} as const;
  assert.throws(()=>validateAiDraft(source,{draft:"Review in 3 days. 1-0-1"}),{code:"data-loss"});
  assert.equal(validateAiDraft(source,{draft:"5 दिन बाद समीक्षा। 1-0-1"}).reviewRequired,true);
});
test("translation accepts the app's languages only", async () => {
  const {parseAiInput} = await import("./clinical_ai.js");
  for (const language of ["ta", "as", "pa"]) {
    assert.equal(parseAiInput({clinicId: "c", task: "translation", text: "Take 1 tablet", language}).language, language);
  }
  for (const language of ["ur", "constructor", "toString", undefined]) {
    assert.throws(() => parseAiInput({clinicId: "c", task: "translation", text: "x", language}), {code: "invalid-argument"});
  }
});

const pdf = Buffer.from("%PDF-1.7\nsample").toString("base64");
const docInput = {clinicId:"demo",task:"lab_document",document:{mimeType:"application/pdf",data:pdf}};
test("report scans accept real PDF/image signatures up to 4 MB only",()=>{
  assert.equal(parseAiInput(docInput).document?.mimeType,"application/pdf");
  const png = Buffer.from([0x89,0x50,0x4e,0x47,0x0d,0x0a,0x1a,0x0a,1,2]).toString("base64");
  assert.equal(parseAiInput({...docInput,document:{mimeType:"image/png",data:png}}).document?.mimeType,"image/png");
  for (const bad of [
    {...docInput,document:{mimeType:"image/png",data:pdf}},
    {...docInput,document:{mimeType:"application/pdf",data:Buffer.from("MZ executable").toString("base64")}},
    {...docInput,document:{mimeType:"application/pdf",data:Buffer.concat([Buffer.from("%PDF-"),Buffer.alloc(4*1024*1024)]).toString("base64")}},
    {...docInput,document:undefined},
  ]) assert.throws(()=>parseAiInput(bad),{code:"invalid-argument"});
});
test("report scans keep verified rows, flag uncertain ones and drop the rest",()=>{
  const input = parseAiInput(docInput);
  const good = {analyte:"HbA1c",value:7.2,unit:"%",evidence:"HbA1c 7.2 %",lower:null,upper:null,uncertain:false};
  const unsure = {analyte:"HDL cholesterol",value:44,unit:"mg/dL",evidence:"HDL cholesterol 44 mg/dL",uncertain:true};
  const draft = validateAiDraft(input,{report:{patient_name:"R Kumar",report_id:"LAB-1",collected_on:"2026-10-10",lab_name:null},
    observations:[good,unsure,{...good,value:9.9}]});
  assert.equal(draft.observations?.length,2);
  assert.equal(draft.dropped,1);
  assert.equal(draft.observations?.[1].uncertain,true);
  assert.equal(draft.report?.collected_on,"2026-10-10");
  assert.equal(validateAiDraft(input,{report:{collected_on:"10/10/2026"},observations:[]}).report?.collected_on,null);
});
test("decision support cites supplied facts only and never invents numbers",()=>{
  const facts = [{id:"a1",kind:"allergy",text:"Penicillin, moderate, skin rash"},{id:"l1",kind:"observation",text:"HbA1c 7.2 % (target <7.0)",date:"2026-10-10"}];
  const input = parseAiInput({clinicId:"demo",task:"decision_support",facts});
  const draft = validateAiDraft(input,{considerations:[
    {title:"Review the documented penicillin allergy",detail:"Confirm the reaction with the patient.",source_ids:["a1"]},
    {title:"HbA1c above target",detail:"HbA1c is 7.2 % against a target of 7.0.",source_ids:["l1"]},
    {title:"Start metformin 500 mg",detail:"Twice daily.",source_ids:["l1"]},
    {title:"Unknown",detail:"Cites nothing real.",source_ids:["zz"]},
  ]});
  assert.equal(draft.considerations?.length,2);
  assert.equal(draft.dropped,2);
  for (const bad of [[],[{id:"x",kind:"diagnosis",text:"t"}],[{id:"a",kind:"note",text:"t"},{id:"a",kind:"note",text:"u"}]]) {
    assert.throws(()=>parseAiInput({clinicId:"demo",task:"decision_support",facts:bad}),{code:"invalid-argument"});
  }
});
test("results written as words are drafted only when the report says exactly that",()=>{
  const text="URINE ROUTINE\nProtein\tPositive\tNegative\npH 6.0 4.5-8.0\nHBsAg Non-reactive\nTSH <0.01 uIU/mL 0.4-4.0\nBase excess -2.5 mmol/L";
  const source={clinicId:"demo",task:"lab_text",text} as const;
  const run=(row:object)=>validateAiDraft(source,{observations:[{value:null,text_result:null,unit:"",...row},{analyte:"pH",value:6,unit:"",evidence:"pH 6.0 4.5-8.0",lower:4.5,upper:8}]});
  const protein=run({analyte:"Protein",text_result:"Positive",evidence:"Protein Positive Negative",range_text:"Negative",section:"URINE ROUTINE"});
  assert.equal(protein.textResults,true);
  assert.deepEqual([protein.observations?.[0].value,protein.observations?.[0].text_result,protein.observations?.[0].range_text,protein.observations?.[0].section],[null,"Positive","Negative","URINE ROUTINE"]);
  assert.equal(protein.observations?.[1].unit,"");
  assert.equal(run({analyte:"TSH",text_result:"<0.01",unit:"uIU/mL",evidence:"TSH <0.01 uIU/mL 0.4-4.0",lower:0.4,upper:4}).dropped,0);
  assert.equal(run({analyte:"Base excess",value:-2.5,unit:"mmol/L",evidence:"Base excess -2.5 mmol/L"}).dropped,0);
  for(const bad of [
    {analyte:"HBsAg",text_result:"reactive",evidence:"HBsAg Non-reactive"},
    {analyte:"TSH",text_result:"0.01",unit:"uIU/mL",evidence:"TSH <0.01 uIU/mL 0.4-4.0"},
    {analyte:"TSH",value:0.01,unit:"uIU/mL",evidence:"TSH <0.01 uIU/mL 0.4-4.0"},
    {analyte:"Protein",text_result:"Trace",evidence:"Protein Positive Negative"},
    {analyte:"Base excess",value:2.5,unit:"mg",evidence:"Base excess -2.5 mmol/L"},
    {analyte:"Protein",evidence:"Protein Positive Negative"},
  ]) assert.equal(run(bad).dropped,1,JSON.stringify(bad));
  assert.equal(run({analyte:"Protein",text_result:"Positive",evidence:"Protein Positive Negative",range_text:"Nil",section:"SEROLOGY"}).observations?.[0].range_text,"");
});
test("a very long report keeps the first 100 rows and counts the rest",()=>{
  const row={analyte:"HbA1c",value:7.2,unit:"%",evidence:"HbA1c 7.2 %"};
  const draft=validateAiDraft(parseAiInput(docInput),{observations:Array.from({length:104},()=>row)});
  assert.equal(draft.observations?.length,100);assert.equal(draft.dropped,4);
});
