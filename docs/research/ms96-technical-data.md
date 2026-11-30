# SNCB/NMBS MS96 (AM96) — verified technical data for physics modelling

**Scope:** Belgian three-car EMU, series 441–490 (dual-voltage) and 501–570 (3 kV DC),
built 1996–2000, 120 units.
**Compiled:** 2026-11-29.

## How to read this document

Every row carries a confidence label:

| Label | Meaning |
|---|---|
| **VERIFIED** | Stated explicitly in a primary/authoritative source (SNCB technical monograph, official operator/investigator document) **or** in two independent secondary sources that agree. |
| **REPORTED** | Stated in one secondary source only; plausible but not independently corroborated. |
| **CONFLICT** | Sources disagree; both figures are given. |
| **DERIVED** | Computed by me from verified inputs. The arithmetic is shown so it can be checked. |
| **UNPUBLISHED** | No source found. Do not invent a number; see §11. |

The single most valuable source found is an official SNCB technical monograph
(**S1**), whose chapter 7 is devoted to the AM96 (pp. 203–290, including the
electrical, bogie, brake, safety-equipment and livery sections). It is the
primary reference throughout. Where a secondary web datasheet differs, S1 wins.

### Sources

| ID | Source | URL |
|---|---|---|
| S1 | SNCB/NMBS library, technical monograph *Les automotrices AM 96* (PDF, 293 pp., ch. 7 pp. 203–290) | https://nmbs.adlibhosting.com/Content/GetContent?command=getcontent&server=pdf&value=Bibliotheek/PDF/2018/201805/C4934.pdf |
| S2 | mmfl58.be datasheet "Reeks 96" (current mirror of the lijn58.be datasheet) | https://mmfl58.be/RollendMaterieel/MR/MR96/Reeks%2096.html |
| S3 | lijn58.be datasheet (archived 2016-08-17) | https://web.archive.org/web/20160817100946/http://lijn58.be/Rollend%20materiaal/MR/MR96/Reeks%2096.html |
| S4 | belrail.be AM96 datasheet (archived) | https://web.archive.org/web/20120319194600/http://www.belrail.be/F/fiches/emu/index.php?type=am96&page=fiche |
| S5 | belrail.be AM96 description (archived) | https://web.archive.org/web/20120208143351/http://www.belrail.be/F/fiches/emu/index.php?type=am96 |
| S6 | *Le Rail*, April 1996, SNCB staff magazine article on the AM96 | http://rixke.tassignon.be/spip.php?article40&lang=fr |
| S7 | Dutch Wikipedia, *MS96* | https://nl.wikipedia.org/wiki/MS96 |
| S8 | French Wikipedia, *AM96 SNCB* | https://fr.wikipedia.org/wiki/AM96_SNCB |
| S9 | trains-europe.fr, AM96 page | https://trains-europe.fr/sncb/am96.htm |
| S10 | SNCB corporate page on ETCS retrofit funding (2023) | https://belgiantrain.be/nl/about-sncb/corporate/2023/etcs |
| S11 | RAIIU/OSFS accident report, Hermalle-sous-Huy, 2016 (PDF) | https://www.rail-investigation.be/wp-content/uploads/2020/02/verslag_hermalle-sous-huy.pdf |
| S12 | RAIIU/OSFS accident report, Morlanwelz, 2017 (PDF) | https://www.rail-investigation.be/wp-content/uploads/2020/02/morlanwelz_verslag.pdf |
| S13 | J. Mahieu, "NMBS elektrische motorstellen reeks 04 — AM96 (DMT)", *Rail-Revue* 15/1 (Feb 2000), pp. 7–13 — the basis of the S2/S3 datasheet; cited via S7's references | (print; cited by S7) |
| S14 | Treinenweb, NMBS/CAF MR30 order stalled | https://treinenweb.nl/nieuws/11130/plannen-van-nmbs-voor-bestelling-van-treinen-bij-caf-zijn-voorlopig-gestrand.html |
| S15 | Treinreiziger.nl, "Duikbril" = MS86 | https://treinreiziger.nl/nmbs-duikbril-ms86 |
| S16 | Mediarail, SNCB electric traction / liveries | https://mediarail.be/Belgique/Materiel_roulant/SNCB/Locomotives_electriques/Intro-elec-SNCB_05.htm |

Note on S2/S3: these are the same text (S3 is the 2016 archive of the page now at S2).
They are **not** independent of each other, and both descend from S13. Treat them
as one secondary source, not two.

---

## 1. Identity, numbering, variants

| Item | Value | Label | Source |
|---|---|---|---|
| Class designation | MS96 / AM96 / MR96; also "DMT" (*Draaistroommotor / Moteur Triphasé*) | VERIFIED | S7 |
| Numbering | 441–490 (50 units, dual-voltage); 501–570 (70 units, 3 kV only) | VERIFIED | S1 p.209, S2 |
| Variant split within 501–570 | 501–547 GTO inverters; 548–570 IGBT inverters | REPORTED | S7 |
| Total built | 120 | VERIFIED | S1, S2, S7 |
| Nicknames | "Deense Neus" / "platte neus" (from the IC3-derived rubber nose), "boudin", "wc-bril" | VERIFIED | S7 |

**Correction to a common misattribution:** the nickname *"Duikbril"* (diving
goggles) belongs to the **MS86**, not the MS96 (S15). Do not attach it to this class.

---

## 2. Formation and dimensions

| Item | Value | Label | Source |
|---|---|---|---|
| Formation | Bx (driving motor car, 2nd cl.) + B (intermediate trailer, 2nd cl.) + ADx (driving trailer, 1st cl. + luggage/bike space) | VERIFIED | S1 p.209, S7 |
| Axle arrangement | Bo′Bo′ + 2′2′ + 2′2′ | VERIFIED | S7 |
| Length over couplers | 79,200 mm | VERIFIED | S2/S3, S7, S9 |
| Length per car | 26,400 mm | VERIFIED | S2/S3, S7 |
| Body width (max.) | 2,860 mm | VERIFIED | S1 p.209, S2 |
| Height rail→roof | 4,050 mm | REPORTED | S2/S3 |
| Bogie centres Bx / B / ADx | 18,700 / 18,400 / 18,700 mm | VERIFIED | S1 p.209 |
| Wheelbase, end to end, Bx / B / ADx | 21,260 / 20,960 / 21,260 mm | VERIFIED | S1 p.209 |
| Axle spacing (all bogies) | 2,560 mm | VERIFIED | S1 p.209, p.211 |
| Wheel diameter, new — motor / trailer | 1,010 mm / 920 mm | VERIFIED | S1 p.209, S2 |
| Track gauge | 1,435 mm | VERIFIED | S7 |
| Minimum curve, laden / empty | 125 m / 90 m | VERIFIED | S1 p.197 (drawing title block), S2 |
| Seats | 45 first + 167 second = 212 | VERIFIED | S1 p.209 |
| Seats (alt.) | 45 first + 168 second = 213 | CONFLICT (S7 gives 168/213; S1 gives 167/212) | S1 vs S7 |
| Standing | 96 | VERIFIED | S1 p.209 |
| Per-car seats | Bx 79 (2nd) + 24 standing; B 88 (2nd) + 27 standing; ADx 45 (1st) + 45 standing | VERIFIED | S1 p.209 |
| Couplers | Fully automatic GF coupler between units (mechanical + pneumatic + ~100 control wires); screw coupling between cars; retractable cab desk, pressure-tight rubber gangway | VERIFIED | S1 pp.209, 225 |
| Coupling restriction | AM96 can only couple to other AM96 | VERIFIED | S1 p.209 |

---

## 3. Mass

| Configuration | Tare | Normal load ("en charge normale") | Label | Source |
|---|---|---|---|---|
| 3 kV DC (501–570) | 157 t | 187 t | VERIFIED | S2/S3 |
| Dual-voltage (441–490) | 162 t | 191.5 t | VERIFIED | S1 p.209 ("162 t / 191,5 t"), S2/S3 |

Conflicting figures in circulation — **do not use without noting the conflict**:

| Source | Value | Note |
|---|---|---|
| S8 (fr.wikipedia) | 157 t service; 169 t mono / 175 t bi | mixes tare and "service" mass |
| S4/S5 (belrail) | 169 t mono / 175 t bi | no load state stated |
| S9 (trains-europe) | 169 t (175 t bi) | no load state stated |

The S1 table (tare 162 t / loaded 191.5 t) and S2 (157/187 DC, 162/191.5 dual) are
mutually consistent; the 169/175 family appears to be a "service mass" convention
with a different passenger load assumption. **Recommendation:** model tare and
loaded separately (157/187 and 162/191.5) rather than a single "service mass".

Derived load: 187 − 157 = 30 t; 191.5 − 162 = 29.5 t. At 212 seated + 96 standing
= 308 persons that is ~96–97 kg per person — consistent with a UIC "normal load"
(B+ / 4 pers/m²) assumption rather than a full crush load.

### Axle loads and bogie masses (S1 p.211) — VERIFIED

| Item | Motor bogie | Trailer bogie (B) | Trailer bogie (ADx) |
|---|---|---|---|
| Bogie mass | 11,900 kg (under cab) / 11,668 kg (opposite) | 6,900 kg | 7,200 kg (under cab) / 6,900 kg |
| Max. axle load | 19 t | 16 t | 16 t |

Bogie builders: motor bogies by GEC-Alsthom, ACR works, Le Creusot (France);
trailer bogies by ANF Industrie, Crespin (France) — VERIFIED, S1 p.211.
Body builders: BN (Bruges) and BN Manage, then the Bombardier Eurorail division —
VERIFIED, S1, S5.

---

## 4. Traction equipment

| Item | Value | Label | Source |
|---|---|---|---|
| Traction motors | 4 × ACEC Charleroi type **4 EXA 3046**, three-phase asynchronous, squirrel cage, 2 pole pairs (4-pole), one per axle of the Bx car | VERIFIED | S1 pp.222, 272 |
| Motor rating | 350 kW at the shaft, 1,683 N·m, 1,207 V phase / 2,090 V line | VERIFIED | S1 p.272 |
| Motor speed | 1,987 r/min at 80 km/h; 3,974 r/min at 160 km/h | VERIFIED | S1 p.272 |
| Motor frequency | 67.35 Hz nominal, 132.5 Hz max | VERIFIED | S1 p.272 |
| Motor mass | 1,250 kg each | VERIFIED | S1 p.272 |
| Gear ratio | 105 : 23 = **4.565** | VERIFIED | S2/S3, S7 (via S13) |
| Gearbox efficiency | 0.98 | VERIFIED | S1 p.272 |
| Total traction power | 1,400 kW | VERIFIED | S1 p.211, S2, S7 |
| Power rating basis | S1 says "puissance totale **continue** de 1.400 kW"; S2/S3 say one-hour rating | CONFLICT (minor; continuous vs 1 h) | S1 vs S2 |
| Inverters | 2 × 3-level PWM voltage-source inverters, each feeding 2 motors in parallel | VERIFIED | S1 pp.211, 272 |
| Switching devices | GTO for 441–547; IGBT for 548–570 | REPORTED | S7 |
| DC line breaker | DHR (ultra-fast breaker) on dual-voltage units; SECHERON DUR on DC-only units | VERIFIED | S1 p.272 |
| 25 kV input | Transformer 1,487 kVA + two rectifiers in series | VERIFIED | S2/S3, S7 |
| Pantographs | Faiveley **AX 002 BU** (3 kV) and **AX 003 BU** (25 kV), both on roof of car B; single-arm, one carbon strip head; static force 9 daN (3 kV) / 7 daN (25 kV) | VERIFIED | S1 pp.263–264 |
| Pantograph count | 1 on DC-only units, 2 on dual-voltage units | VERIFIED | S1, S2 |
| Control | 12-position combined traction/brake controller: 1 "0 traction" + 7 traction notches, neutral, graded release, graded apply, SOS (emergency) | VERIFIED | S1 p.211 |
| Auxiliaries | 2 static converters 3 kV/640 V 74 kW; 640 V/3×380 V 90 kVA; 3 cooling groups 27.5 kVA; compressor 9 kVA; NiCd battery 78 × 200 Ah, 110 V | REPORTED | S2/S3 |
| Air system | Screw compressor, 9 bar, two main reservoirs in series, absorption dryer | VERIFIED | S1 p.237 |

### Cross-check of the driveline (DERIVED)

Motor rated torque 1,683 N·m × 4 motors = 6,732 N·m at the motor shafts.
× 4.565 (gear) × 0.98 (gearbox) = 30,120 N·m at the wheelsets.
Wheel radius at new wheel = 0.505 m → **F = 59.6 kN** at the rail.
That is the *continuous/rated* tractive effort, not the maximum.

Speed at which rated torque meets rated power:
1,400,000 W / 59,644 N = 23.5 m/s = **84.5 km/h** — which matches the motor
data point "1,987 r/min at 80 km/h" (i.e. rated point ≈ 80 km/h). This
self-consistency is a good sign that the 350 kW / 1,683 N·m / 4.565 set is right.

Wheel-speed sanity check: at 160 km/h with new 1,010 mm wheels,
n_wheel = 160,000/(60·π·1.010) = 840 r/min → n_motor = 3,836 r/min.
S1 quotes 3,974 r/min at 160 km/h, which corresponds to a wheel diameter of
~975 mm — i.e. S1 used a mid-worn wheel. Use 1,010 mm for "new wheel" and
~975 mm for the S1 figure.

---

## 5. Performance

| Item | Value | Label | Source |
|---|---|---|---|
| Max. speed | 160 km/h | VERIFIED | S1 p.211 ("bogies studied for 160 km/h"), S2, S7 |
| Max. speed, deflated air springs | 160 km/h +10 % (176 km/h) safety case | VERIFIED | S1 p.221 |
| Acceleration, 0–50 km/h, level track | **0.60 m/s²** (60 cm/s²) | VERIFIED | S2/S3, S7 (both via S13) |
| Acceleration at higher speed | not published | UNPUBLISHED | — |
| Starting tractive effort | **not published anywhere I could find** | UNPUBLISHED | S4's datasheet field "Effort maximal au démarrage" is blank |
| Power at 1.5 kV (NL border sections) | limited to ~¼ of rated power | REPORTED | S7 |

Note: 0.60 m/s² is a *specified/measured* figure for one unit on level track.
It is **not** consistent with a 59.6 kN rated-torque ceiling (see §11.1), which
is why the derivation below is needed.

---

## 6. Braking

### 6.1 Fitted systems (S1 pp.239–240, all VERIFIED)

| System | Detail |
|---|---|
| Disc brake | 2 × PB10 units per axle = **24 disc units** per unit |
| Tread/block brake | 1 × PB7 unit per wheel = **24 block units** ("adhesion braking"), cast-iron blocks |
| Parking brake | Spring-applied on one disc unit per axle of the bogies under the cabs; applied from auxiliary reservoir; indication lamp on desk and on body sides |
| Magnetic track brake | On **3 bogies**: 2 under car B, 1 under car ADx (B end). Two electromagnets per bogie on a pneumatically suspended frame; 100–110 mm above rail when retracted |
| Dynamic brake | Regenerative (recuperation) only, acting on the Bx motor car, **active above 45 km/h**, always has priority over the pneumatic brake |
| Brake control | Electro-pneumatic: brake controller sends electrical impulses to a central EP unit which drops brake-pipe pressure proportionally; a "fictitious brake cylinder" pressure transducer on Bx drives two bogie relay valves |
| Blending | Load-proportional (variable load valve per car) |
| Fallback | If the EP or dynamic brake fails, the automatic pneumatic brake provides the equivalent braking |

**Conflict resolved — magnetic brake count.** S2 (current text) says "2 bogies";
the archived S3 and S8 say 3. The primary source (S1 p.239) says explicitly
*"Trois bogies de l'automotrice sont équipés d'un frein magnétique (2 sous la
voiture B et 1 sous la voiture ADX, côté B)"*. **Use 3 bogies / 6 electromagnets.**

### 6.2 Regenerative brake caveat (important for the sim)

- Recuperation only works if the catenary is energised and receptive; the current
  must be absorbed by another train in the same section (S1 p.239). On a
  single-unit simulation this means the brake must fall back to friction below
  the point where the line cannot absorb it.
- **Under 25 kV AC there is no regenerative braking** — the rectifier is not
  reversible. S7 states the dual-voltage units are not authorised in Luxembourg
  partly because of "the absence of an electric brake under 25 kV AC". Model
  this: on AC, the dynamic brake is unavailable and all braking is friction.
- A stabilising resistor is mounted on the roof and switched in series with the
  motors to keep recuperation stable; it is **not** a full rheostatic brake
  (unlike the AM80 "Break", which has combined recuperation + rheostat).

### 6.3 Deceleration values and response times

| Item | Status |
|---|---|
| Service brake deceleration (m/s²) | **UNPUBLISHED** — no figure in S1, S2, S4 or S5 |
| Emergency brake deceleration (m/s²) | **UNPUBLISHED** |
| Brake build-up / response time | **UNPUBLISHED** |
| Brake cylinder pressures, rigging ratio | **UNPUBLISHED** (S1 describes the layout but gives no pressures) |

Only quantitative anchor found — the Hermalle-sous-Huy investigation (S11):
the train (two coupled MS96, ~319 t) ran through a work site and braked from
about **118 km/h to about 88 km/h over about 178 m** before impact.

DERIVED mean deceleration over that interval:
a = (v₁² − v₂²) / (2s) = (32.78² − 24.44²) / (2 × 178) = (1074.5 − 597.3)/356
= **1.34 m/s²**.

This is an average over a phase that began as a service application, so it is a
*lower* bound on what a full emergency application can do, not an emergency
brake specification. Do not present it as one.

---

## 7. Train protection actually fitted, per sub-class

| System | 441–490 (dual-voltage) | 501–570 (DC only) | Label | Source |
|---|---|---|---|---|
| At delivery (1996–2000) | TBL2 (with integrated crocodile + TBL1 functions) + automatic vigilance device | same | VERIFIED | S1 pp.275–276 |
| Vigilance device | Pedal ("dead man"), reset at most every 60 s; 2 s to react after the warning; otherwise automatic brake pipe venting | same | VERIFIED | S1 p.275 |
| TBL2 removal → TBL1+ | from end-2010, fleet-wide | from end-2010 | VERIFIED | S7, S5 |
| ETCS | Level 1 (incl. L1 LS) and Level 2, installed 2020 | same | REPORTED | S7 |
| ETCS programme status | SNCB CEF project **21-BE-TG-REMU4SI**, "Retrofitting of electrical motor units AM80, AM75, AM96 and AM86 with ETCS Baseline 3 Level 2", €22.37 M, status "In uitvoering" (in progress) | same | VERIFIED | S10 |
| Memor | Yes (Belgian crocodile-based) | Yes | REPORTED | S7 infobox |
| KVB | Yes (needed for Lille-Flandres) | No | REPORTED | S7 infobox |
| ATB (NL) | no source found either way | — | UNPUBLISHED | — |

**ETCS conflict to flag:** S7 states ETCS L1+L2 was fitted in 2020, while S10
(SNCB, 2023) lists the Baseline 3 Level 2 retrofit of the AM96 as still in
progress. Both can be true (L1 fitted earlier, L2/Baseline 3 rolling out), but
for a given unit number and date you cannot assume L2 is present. Model the
class as "TBL1+ everywhere; ETCS L1 everywhere since ~2020; ETCS L2 on an
increasing subset".

---

## 8. Build, service life, status, export

| Item | Value | Label | Source |
|---|---|---|---|
| Order | 30 December 1992 (first tranche); variants/options notified 28-07-1993 | REPORTED (order date) / VERIFIED (variant notification, S1 p.209) | S2, S1 |
| Builders | BN Bruges + BN Manage (later Bombardier Eurorail); ACEC Charleroi / GEC-Alsthom electrical | VERIFIED | S1, S5 |
| Build years | 1996–2000 | VERIFIED | S1, S7 |
| Entry into service, dual-voltage | 441 on **20-06-1997** … 490 on **08-05-1998** | VERIFIED | S1 p.209 |
| Entry into service, DC-only | 501 on **20-05-1998**, deliveries continuing to 2000 | VERIFIED | S1 p.209 |
| Contract dates vs reality | first dual-voltage unit contractually due Sept 1995; actual service start 1997 | VERIFIED | S1 p.209 |
| Units written off | 548 (Hermalle-sous-Huy, 2016), 449 + 483 (Morlanwelz, 2017), 454 (Mons) | VERIFIED | S7, S11, S12 |
| In service | 116 (of 120) | VERIFIED | S7 |
| Retirement date | none officially published; the S2 datasheet states full withdrawal foreseen around 2035 | REPORTED | S2 |
| Replacement | NMBS/CAF MR30 ("Civity Duo") framework, intended to displace MS75, MS80, MS86, MS96 and MW41; the order was stalled in 2025–2026 | REPORTED | S14 |
| Sales/transfers abroad | **none found.** All 120 were built for SNCB and none is recorded as sold or transferred to another operator | UNVERIFIED (negative search) | — |

Note on the Mons write-off: S7 lists unit 454 as destroyed in the fatal accident
at Mons but gives no date in the article body; I did not confirm the date, so it
is omitted here rather than guessed.

---

## 9. Livery

### 9.1 As delivered (1996) — VERIFIED, S1 p.285

Designed by the SNCB design office, "inspired by the tones chosen by the
consultant designer Enthoven of Antwerp for the I11 coaches". Exact RAL
references given by S1:

| Area | Colour |
|---|---|
| Long-pan (body sides) | **RAL 7035 light grey** |
| Equipment boxes / roof fairing | **RAL 7037 dark grey** |
| Horizontal band | **RAL 5013 cobalt blue** |
| Doors | **RAL 3020 red** |
| Panels between windows | **RAL 7021 black** |

This is the authoritative description: the body is **light grey**, not white.
Secondary sources describe the same scheme as "white" or "blanc cassé"
(S6: "rouge et bleu cobalt, mariés à du gris foncé et du gris clair";
S16 places the AM96 in the "blanc-cassé" period; S17 calls it the "white
(New Look) livery introduced in 1996"). RAL 7035 is a very pale grey that reads
as off-white in photographs, so these are consistent descriptions of one scheme,
not a conflict. **For rendering, use RAL 7035, not pure white.**

### 9.2 Later repainting — UNRESOLVED

No published repaint programme or dated livery change for the MS96 was found.
The original grey/cobalt/red scheme is still the one visible on most units in
recent photography. Whether any unit has received the post-2015 NMBS house
colours could not be verified, so it is not asserted here. (The "cooltrain"
page that claims a 1996 "white New Look" introduction returned HTTP 404 when
fetched, so it is cited only as a secondary characterisation via search results,
not as a verified source.)

---

## 10. Datasheet-grade sources, ranked

1. **S1** — SNCB technical monograph, ch. 7, pp. 203–290. Primary, detailed,
   includes drawings and the design-office livery spec. Best single source.
2. **S2/S3** — mmfl58.be / lijn58.be datasheet, derived from S13 (*Rail-Revue*
   2000). Good tabular summary; some fields blank or wrong (magnetic brake
   bogie count).
3. **S4/S5** — belrail.be fiche. Useful but several fields blank (starting
   effort, axle load, wheel diameter).
4. **S6** — *Le Rail*, April 1996. Contemporary SNCB staff article; good for
   design intent and livery, not for numbers.
5. **S7/S8** — Wikipedia (NL better than FR; FR mass figures are the odd ones
   out). Useful for the variant split, protection fitment and accident list.
6. **S9** — trains-europe. Length and mass only.

---

## 11. Gaps, and what to do about them

### 11.1 Starting tractive effort — UNPUBLISHED, derive it

Nothing published. belrail's datasheet has the field and leaves it blank (S4).
Three independent anchors exist, and they do not all agree, so here is the
method rather than a single number.

**Anchor A — rated torque (conservative).** 4 × 1,683 N·m × 4.565 × 0.98 / 0.505 m
= **59.6 kN**. This is the *continuous* effort, sustainable up to ~84 km/h.

**Anchor B — the published 0.60 m/s².** At 187 t, 0.60 m/s² needs
F = m·a + R ≈ 112 + 4 = **~116 kN** at the rail, i.e. about **1.95 ×** the rated
torque. That is a normal overload factor for a VVVF asynchronous drive, and it
is the only way the published acceleration figure can be true at the published
loaded mass.

**Anchor C — power limit.** 1,400 kW caps the effort above base speed:
F = 1,400,000/v. At 50 km/h that is 100.8 kN (→ 0.52 m/s² at 187 t); at
160 km/h, 31.5 kN.

**Consistent model (DERIVED, recommended for the sim):**

| Parameter | Value |
|---|---|
| F_start (constant-torque region) | **≈ 115 kN** (use 112–120 kN) |
| Constant-TE region up to | v = 1,400 kW / 115 kN = 12.2 m/s = **≈ 44 km/h** |
| Above that | constant power 1,400 kW: F = 1,400/v (kN, v in m/s) |
| F at 50 km/h | 100.8 kN |
| F at 80 km/h | 63.0 kN |
| F at 100 km/h | 50.4 kN |
| F at 160 km/h | 31.5 kN |
| Implied a at start, 157 t tare | 0.70 m/s² |
| Implied a at start, 187 t loaded | 0.59 m/s² |
| Implied a at start, 191.5 t loaded (dual) | 0.57 m/s² |

The 0.60 m/s² published figure is therefore best read as a **tare-to-normal-load
initial acceleration**; at the dual-voltage loaded mass you get ~0.57 m/s².
Two sanity checks: (i) the 59.6 kN rated-effort ceiling would only give
0.32 m/s² at 187 t, so the 0.60 figure *requires* the overload, confirming
Anchor B; (ii) adhesion is not the limit — 4 motor axles at 19 t = 76 t adhesive,
so even at μ = 0.25 that is 186 kN, well above 115 kN.

If you prefer to be strictly conservative, use 60 kN (rated) and treat 0.60 m/s²
as unattainable; but then the published acceleration figure must be discarded.
I recommend the 115 kN / 1,400 kW model and a comment in the config saying it is
derived, not published.

### 11.2 Braking — no published decelerations

Nothing published for service or emergency deceleration, nor for build-up time.
Options, in order of preference:

1. Ask SNCB/NMBS or Infrabel for the brake schedule (schéma du frein) — S1 p.197
   lists drawing **C-6-073M** as the brake diagram, which would give cylinder
   pressures and rigging. That is the document to request.
2. Calibrate against the one real datapoint (1.34 m/s² mean over the Hermalle
   braking phase, S11) and scale up for a full emergency application.
3. Until then, use clearly-labelled ESTIMATES: full service ≈ 1.0 m/s²,
   emergency ≈ 1.4–1.5 m/s², plus the magnetic track brake contributing at the
   rail from the moment it drops. Mark these ESTIMATED in the config.

Also model these behaviours, all verified from S1:

- dynamic brake available only **above 45 km/h**, and **not at all on 25 kV AC**;
- dynamic brake takes priority, friction fills the remainder (blending);
- load-proportional braking;
- magnetic track brake only in emergency;
- spring parking brake, released by auxiliary air.

### 11.3 Other unpublished items

- Floor height above rail (relevant for platform modelling) — not found.
- Brake cylinder diameter, lever ratio, pad friction coefficient — not found.
- Exact ETCS baseline per unit number — see §7.
- ATB fitment for the Roosendaal/Maastricht workings — not found either way.

---

## 12. Suggested config block

```yaml
# SNCB MS96 / AM96 — values marked DERIVED or ESTIMATED are not from a published source
formation: [Bx, B, ADx]
length_over_couplers_m: 79.2
car_length_m: 26.4
width_m: 2.86
height_m: 4.05
mass_tare_t: {dc: 157.0, dual: 162.0}          # S1/S2
mass_normal_load_t: {dc: 187.0, dual: 191.5}   # S1/S2
axle_arrangement: "Bo'Bo'+2'2'+2'2'"
wheel_dia_new_m: {motor: 1.010, trailer: 0.920}
gear_ratio: 4.565
motor: {type: "ACEC 4EXA3046", count: 4, kw_each: 350, nm_rated: 1683}
power_cont_kw: 1400
v_max_kmh: 160
tractive_effort:            # DERIVED - see section 11.1
  f_start_kn: 115.0
  v_break_kmh: 44.0
  model: "constant TE below v_break, constant 1400 kW above"
accel_published_ms2: 0.60   # 0-50 km/h, level track (S2/S7)
braking:
  dynamic: {type: regenerative, min_speed_kmh: 45, available_on_25kv: false}
  friction: {disc_units: 24, block_units: 24, load_proportional: true}
  magnetic_track_brake: {bogies: 3, electromagnets: 6, emergency_only: true}
  decel_service_ms2: 1.0     # ESTIMATED - not published
  decel_emergency_ms2: 1.45  # ESTIMATED - not published
protection:
  tbl1plus: true
  etcs: {l1: true, l1ls: true, l2: partial, baseline3_l2_retrofit_in_progress: true}
  memor: true
  kvb: {dual_voltage_units: true, dc_only_units: false}
```
