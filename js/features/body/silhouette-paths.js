// =========================================================
// js/features/body/silhouette-paths.js
// SVG del cuerpo, limpio, con data-zone y data-label en cada pieza.
// =========================================================

export const SILHOUETTE_SVG = `
<svg id="gymtrack-silhouette" xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 750" preserveAspectRatio="xMidYMid meet">

  <!-- ========================================================= -->
  <!-- VISTA FRONTAL -->
  <!-- ========================================================= -->
  <g class="sil-view" data-view="front">

    <!-- Piernas inferiores -->
    <path class="sil-piece" data-zone="tibialis" data-label="Tibial anterior" id="front-lower-leg-right-outer" d="M 246 595 L 241 610 L 241 621 L 247 664 L 272 729 L 262 598 Z"/>
    <path class="sil-piece" data-zone="tibialis" data-label="Tibial posterior" id="front-lower-leg-left-inner" d="M 133 595 L 114 597 L 102 729 L 115 703 L 120 684 L 132 662 L 132 640 L 135 626 Z"/>
    <path class="sil-piece" data-zone="tibialis" data-label="Tibial anterior" id="front-lower-leg-left-outer" d="M 99 581 L 85 607 L 79 629 L 84 702 L 79 733 L 91 731 L 94 727 L 105 612 L 105 599 Z"/>
    <path class="sil-piece" data-zone="tibialis" data-label="Tibial posterior" id="front-lower-leg-right-inner" d="M 276 577 L 269 607 L 281 733 L 298 733 L 294 708 L 298 628 Z"/>

    <!-- Rodillas (decorativas) -->
    <path class="sil-piece sil-decor" id="front-knee-right" d="M 247 527 L 241 553 L 237 565 L 237 569 L 239 572 L 242 583 L 245 588 L 262 589 L 271 571 L 271 555 Z"/>
    <path class="sil-piece sil-decor" id="front-knee-left" d="M 127 527 L 104 553 L 104 574 L 113 588 L 131 588 L 133 583 L 134 574 L 136 569 L 136 564 L 134 559 L 131 540 Z"/>

    <!-- Muslos (cuádriceps) -->
    <path class="sil-piece" data-zone="quads" data-label="Vasto medial" id="front-thigh-left-inner" d="M 102 434 L 98 469 L 98 524 L 100 546 L 122 520 L 110 501 Z"/>
    <path class="sil-piece" data-zone="quads" data-label="Vasto medial" id="front-thigh-right-inner" d="M 228 430 L 209 485 L 224 546 L 236 549 L 240 522 L 229 488 Z"/>
    <path class="sil-piece" data-zone="quads" data-label="Vasto lateral" id="front-thigh-right-outer" d="M 270 428 L 265 500 L 251 520 L 273 545 L 277 528 L 277 464 Z"/>
    <path class="sil-piece" data-zone="quads" data-label="Vasto lateral" id="front-thigh-left-outer" d="M 145 423 L 147 486 L 134 526 L 137 549 L 150 548 L 167 486 L 155 445 Z"/>

    <!-- Caderas (flexores) -->
    <path class="sil-piece" data-zone="hip_flexors" id="front-hip-right-outer" d="M 252 357 L 243 375 L 234 416 L 235 483 L 245 515 L 256 499 L 266 424 L 263 379 Z"/>
    <path class="sil-piece" data-zone="hip_flexors" id="front-hip-left-outer" d="M 122 357 L 111 379 L 107 424 L 117 497 L 129 514 L 139 481 L 139 404 L 131 373 Z"/>

    <!-- Oblicuos -->
    <path class="sil-piece" data-zone="obliques" id="front-abdomen-right-side" d="M 227 349 L 225 351 L 214 393 L 199 413 L 204 467 L 225 414 L 232 376 L 243 355 Z"/>
    <path class="sil-piece" data-zone="obliques" id="front-abdomen-left-side" d="M 148 347 L 131 353 L 150 404 L 152 423 L 159 435 L 169 468 L 179 415 L 163 394 Z"/>

    <!-- Antebrazos flexores -->
    <path class="sil-piece" data-zone="forearm_flexors" id="front-forearm-right-inner" d="M 292 273 L 292 292 L 302 315 L 321 337 L 346 379 L 355 374 Z"/>
    <path class="sil-piece" data-zone="forearm_flexors" id="front-forearm-left-inner" d="M 80 271 L 21 368 L 20 372 L 26 379 L 50 340 L 70 316 L 81 290 Z"/>
    <path class="sil-piece" data-zone="forearm_flexors" id="front-forearm-left-outer" d="M 56 265 L 39 283 L 24 334 L 2 374 L 17 366 L 71 277 L 62 279 Z"/>
    <path class="sil-piece" data-zone="forearm_flexors" id="front-forearm-right-outer" d="M 317 264 L 313 276 L 301 275 L 356 367 L 374 376 L 350 335 L 337 287 Z"/>

    <!-- Abdomen -->
    <path class="sil-piece" data-zone="abs" id="front-upper-abdomen-right" d="M 253 216 L 222 224 L 226 239 L 228 311 L 243 299 L 247 293 L 249 262 L 257 239 Z"/>
    <path class="sil-piece" data-zone="abs" id="front-abdomen-center-right" d="M 192 216 L 194 403 L 207 390 L 211 368 L 219 348 L 217 239 L 212 224 Z"/>
    <path class="sil-piece" data-zone="abs" id="front-upper-abdomen-left" d="M 122 216 L 117 238 L 125 268 L 128 294 L 147 313 L 147 236 L 153 223 Z"/>
    <path class="sil-piece" data-zone="abs" id="front-abdomen-center-left" d="M 182 215 L 165 221 L 156 241 L 154 344 L 167 388 L 181 402 L 184 254 Z"/>

    <!-- Brazo superior (bíceps) -->
    <path class="sil-piece" data-zone="biceps_short" id="front-upper-arm-right-gray" d="M 269 187 L 266 197 L 265 207 L 287 248 L 307 268 L 311 259 L 296 210 Z"/>
    <path class="sil-piece" data-zone="biceps_short" id="front-upper-arm-left-gray" d="M 104 187 L 82 206 L 77 212 L 64 255 L 64 258 L 68 267 L 86 248 L 109 202 Z"/>

    <!-- Trapecio / cuello -->
    <path class="sil-piece" data-zone="neck" id="front-trapezius-left" d="M 168 94 L 156 114 L 137 133 L 114 141 L 110 168 L 143 148 L 182 147 L 183 126 Z"/>
    <path class="sil-piece" data-zone="neck" id="front-trapezius-right" d="M 209 91 L 191 126 L 191 147 L 233 150 L 265 168 L 260 139 L 238 133 L 221 118 L 217 112 Z"/>

    <!-- Cabeza (decorativa) -->
    <path class="sil-piece sil-decor" id="front-head" d="M 187 0 L 186 2 L 160 12 L 151 46 L 158 73 L 173 87 L 189 94 L 203 86 L 216 72 L 222 38 L 215 11 L 188 2 Z"/>

    <!-- Brazo superior (bíceps) -->
    <path class="sil-piece" data-zone="biceps_long" id="front-upper-arm-right-highlight" d="M 261 213 L 261 231 L 276 257 L 283 269 L 286 271 L 290 265 L 282 252 L 267 221 L 263 214 Z"/>
    <path class="sil-piece" data-zone="biceps_long" id="front-upper-arm-left-highlight" d="M 112 211 L 107 221 L 98 238 L 89 255 L 85 261 L 86 271 L 94 260 L 104 241 L 112 228 Z"/>

    <!-- Pecho -->
    <!-- Pecho superior, medio e inferior, separados por el mismo hueco que los demás músculos -->
    <path class="sil-piece" data-zone="chest" data-subzone="chest_upper" id="front-chest-left-upper" d="M 141 159 L 179 159 L 179.3 169 Q 148 174 114.3 183 L 113 175 Z"/>
    <path class="sil-piece" data-zone="chest" data-subzone="chest_mid" id="front-chest-left-mid" d="M 115.3 189 Q 148 180 179.5 175 L 179.8 188 Q 148 192 117 200 Z"/>
    <path class="sil-piece" data-zone="chest" data-subzone="chest_lower" id="front-chest-left" d="M 118 206 Q 148 197 179.9 194 L 180 206 L 176 209 L 155 217 L 121 209 Z"/>
    <path class="sil-piece" data-zone="chest" data-subzone="chest_upper" id="front-chest-right-upper" d="M 195 158 L 194.55 169 Q 226 174 263.3 183 L 264 181 L 263 177 L 233 157 Z"/>
    <path class="sil-piece" data-zone="chest" data-subzone="chest_mid" id="front-chest-right-mid" d="M 194.3 175 Q 226 180 261 189 L 257 200 Q 226 192 193.8 188 Z"/>
    <path class="sil-piece" data-zone="chest" data-subzone="chest_lower" id="front-chest-right" d="M 193.5 194 Q 226 197 254 208 L 217 217 L 193 207 Z"/>

    <!-- Hombros frontales (deltoides) -->
    <path class="sil-piece" data-zone="front_delts" id="front-shoulder-left" d="M 105 140 L 94 140 L 78 153 L 76 178 L 80 197 L 84 196 L 105 178 L 101 164 L 106 145 Z"/>
    <path class="sil-piece" data-zone="front_delts" id="front-shoulder-right" d="M 268 139 L 269 148 L 272 164 L 269 178 L 294 198 L 297 183 L 297 155 L 286 144 L 272 139 Z"/>

  </g>

  <!-- ========================================================= -->
  <!-- VISTA TRASERA -->
  <!-- ========================================================= -->
  <g class="sil-view hidden" data-view="back">

    <!-- Piernas inferiores (gemelos) -->
    <path class="sil-piece" data-zone="calves" data-label="Gastrocnemio interno" id="back-lower-leg-right-inner" d="M 237 621 L 231 632 L 232 715 L 250 747 L 265 718 L 259 675 L 251 639 Z"/>
    <path class="sil-piece" data-zone="calves" data-label="Gastrocnemio interno" id="back-lower-leg-left-inner" d="M 141 621 L 133 630 L 125 646 L 117 680 L 114 720 L 128 749 L 145 716 L 147 634 Z"/>
    <path class="sil-piece" data-zone="calves" data-label="Gastrocnemio externo" id="back-lower-leg-right-outer" d="M 265 605 L 257 629 L 257 635 L 266 672 L 272 726 L 280 736 L 287 724 L 284 671 L 271 633 Z"/>
    <path class="sil-piece" data-zone="calves" data-label="Gastrocnemio externo" id="back-lower-leg-left-outer" d="M 111 604 L 108 629 L 93 678 L 91 726 L 96 738 L 107 725 L 111 676 L 120 641 L 120 626 Z"/>

    <!-- Rodillas (decorativas) -->
    <path class="sil-piece sil-decor" id="back-knee-right" d="M 250 578 L 247 584 L 238 612 L 250 623 L 257 604 L 260 597 L 256 589 Z"/>
    <path class="sil-piece sil-decor" id="back-knee-left" d="M 130 576 L 118 597 L 118 600 L 127 623 L 140 610 L 138 601 L 131 582 Z"/>

    <!-- Isquios (central) -->
    <path class="sil-piece" data-zone="hamstrings" data-label="Semitendinoso" id="back-thigh-center-left" d="M 180 462 L 168 462 L 156 471 L 170 539 L 182 509 L 183 479 Z"/>
    <path class="sil-piece" data-zone="hamstrings" data-label="Semitendinoso" id="back-thigh-center-right" d="M 196 461 L 193 479 L 195 509 L 206 540 L 222 473 L 210 464 Z"/>

    <!-- Antebrazos extensores -->
    <path class="sil-piece" data-zone="forearm_extensors" id="back-forearm-right-inner" d="M 292 294 L 300 322 L 343 390 L 350 408 L 354 394 L 352 388 L 306 301 Z"/>
    <path class="sil-piece" data-zone="forearm_extensors" id="back-forearm-left-inner" d="M 83 293 L 71 299 L 21 392 L 21 396 L 26 406 L 36 384 L 78 317 Z"/>
    <path class="sil-piece" data-zone="forearm_extensors" id="back-forearm-left-outer" d="M 52 287 L 34 316 L 27 352 L 2 398 L 15 390 L 43 337 L 59 312 Z"/>
    <path class="sil-piece" data-zone="forearm_extensors" id="back-forearm-right-outer" d="M 325 286 L 317 315 L 332 336 L 361 391 L 374 398 L 349 353 L 342 314 Z"/>

    <!-- Dorsal -->
    <path class="sil-piece" data-zone="lats" id="back-upper-back-right" d="M 259 147 L 250 157 L 239 205 L 199 250 L 200 267 L 246 282 L 248 281 L 269 202 L 270 186 Z"/>
    <path class="sil-piece" data-zone="lats" id="back-upper-back-left" d="M 117 147 L 106 185 L 107 200 L 128 282 L 177 267 L 177 249 L 137 203 L 126 155 Z"/>

    <!-- Hombros posteriores (deltoides) -->
    <path class="sil-piece" data-zone="rear_delts" id="back-shoulder-right-gray" d="M 268 140 L 271 164 L 282 184 L 306 200 L 309 167 L 293 149 L 271 142 Z"/>
    <path class="sil-piece" data-zone="rear_delts" id="back-shoulder-left-gray" d="M 110 140 L 88 147 L 67 166 L 69 199 L 70 200 L 89 187 L 102 174 Z"/>

    <!-- Trapecio -->
    <path class="sil-piece" data-zone="traps" id="back-trapezius-right" d="M 209 83 L 197 83 L 201 143 L 197 242 L 231 200 L 242 152 L 258 138 L 230 125 L 212 103 Z"/>
    <path class="sil-piece" data-zone="traps" id="back-trapezius-left" d="M 169 83 L 166 102 L 150 123 L 118 138 L 134 154 L 144 199 L 179 242 L 177 174 L 179 83 Z"/>

    <!-- Cabeza (decorativa) -->
    <path class="sil-piece sil-decor" id="back-head" d="M 173 4 L 154 22 L 154 51 L 170 75 L 209 75 L 222 51 L 223 18 L 210 6 L 192 2 Z"/>

    <!-- Isquios (laterales del muslo trasero) -->
    <path class="sil-piece" data-zone="hamstrings" data-label="Femoral" id="back-hamstring-right" d="M 232 477 L 212 548 L 226 622 L 241 575 L 238 510 Z"/>
    <path class="sil-piece" data-zone="hamstrings" data-label="Femoral" id="back-hamstring-left" d="M 146 475 L 140 506 L 137 575 L 152 622 L 165 554 L 165 543 Z"/>

    <!-- Isquios (externos) -->
    <path class="sil-piece" data-zone="hamstrings" data-label="Semimembranoso" id="back-thigh-right-outer" d="M 109 462 L 103 499 L 105 533 L 110 551 L 112 591 L 129 564 L 132 507 L 137 475 L 117 486 Z"/>
    <path class="sil-piece" data-zone="hamstrings" data-label="Semimembranoso" id="back-thigh-left-outer" d="M 269 461 L 261 484 L 241 475 L 247 511 L 250 564 L 266 592 L 268 552 L 273 534 L 276 500 Z"/>

    <!-- Glúteos -->
    <path class="sil-piece" data-zone="glutes" id="back-glute-left" d="M 167 375 L 114 408 L 113 448 L 119 472 L 175 456 L 178 453 L 185 430 Z"/>
    <path class="sil-piece" data-zone="glutes" id="back-glute-right" d="M 208 374 L 193 428 L 197 453 L 255 472 L 261 451 L 260 408 Z"/>

    <!-- Tríceps cabeza larga (highlight) -->
    <path class="sil-piece" data-zone="triceps_long" id="back-upper-arm-right-highlight" d="M 274 222 L 274 259 L 287 281 L 301 290 L 299 280 L 291 250 L 275 222 Z"/>
    <path class="sil-piece" data-zone="triceps_long" id="back-upper-arm-left-highlight" d="M 100 222 L 85 248 L 74 289 L 86 283 L 100 258 Z"/>

    <!-- Tríceps cabeza lateral (arm) -->
    <path class="sil-piece" data-zone="triceps_lateral" id="back-arm-right" d="M 277 191 L 276 210 L 294 238 L 312 304 L 314 305 L 322 272 L 309 213 L 307 209 Z"/>
    <path class="sil-piece" data-zone="triceps_lateral" id="back-arm-left" d="M 100 189 L 68 210 L 56 267 L 56 277 L 63 304 L 81 240 L 100 210 Z"/>

    <!-- Lumbar -->
    <path class="sil-piece" data-zone="lower_back" id="back-lumbar-right" d="M 201 275 L 198 275 L 200 324 L 192 380 L 242 314 L 245 297 L 244 289 Z"/>
    <path class="sil-piece" data-zone="lower_back" id="back-lumbar-left" d="M 132 289 L 131 296 L 134 314 L 178 373 L 185 380 L 175 313 L 178 275 Z"/>

  </g>

</svg>
`;
