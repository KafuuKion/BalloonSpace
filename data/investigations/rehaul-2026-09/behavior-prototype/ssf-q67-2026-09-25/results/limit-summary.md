# 极限数值检查汇总（summarize.py、phases.py的输出，2026-09-25 03:56）

## 七形状矩阵（fraction 0.995，资产../assets）与cycle对照（legacy为Resources/meshes，f985为同一生成器按0.985）

|fraction run|shape|mode|arm|status|frames|fill max|dP max kPa|crossings|inverted|min tri ratio|committed|used 8|beyond 8|not converged|failed|seed tri|split commits|max outers|
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
|f995|round|tomax|base|completed|420|1.000000|111.79|0|0|1.0072|840|0|0|0|0 |0|0|4|
|f995|round|tomax|extend32|completed|420|1.000000|111.79|0|0|1.0072|840|0|0|0|0 |0|0|4|
|f995|round|tomax10|base|completed|1560|1.000000|111.79|0|0|1.0004|3120|0|0|0|0 |0|0|2|
|f995|round|tomax10|extend32|completed|1560|1.000000|111.79|0|0|1.0004|3120|0|0|0|0 |0|0|2|
|f995|round|cycle|base|completed|541|0.999869|110.40|0|0|0.0482|1082|51|0|36|0 |0|0|8|
|f995|round|cycle|extend32|completed|541|0.999869|110.40|0|0|0.0441|1093|61|43|0|11 {'budgetExhausted@0': 10, 'budgetExhausted@1': 1}|0|21|32|
|f995|notes|tomax|base|completed|420|1.000000|171.61|0|0|1.0107|840|0|0|0|0 |0|0|6|
|f995|notes|tomax|extend32|completed|420|1.000000|171.61|0|0|1.0107|840|0|0|0|0 |0|0|6|
|f995|notes|tomax10|base|completed|1560|1.000000|171.61|0|0|1.0006|3120|0|0|0|0 |0|0|3|
|f995|notes|tomax10|extend32|completed|1560|1.000000|171.61|0|0|1.0006|3120|0|0|0|0 |0|0|3|
|f995|notes|cycle|base|completed|541|0.999885|169.72|0|0|0.0339|1083|36|0|32|1 {'seedTriangleInfeasible@0': 1}|1|2|8|
|f995|notes|cycle|extend32|completed|541|0.999885|169.72|0|0|0.0306|1104|41|39|0|22 {'budgetExhausted@0': 10, 'budgetExhausted@1': 9, 'seedTriangleInfeasible@0': 1, 'budgetExhausted@2': 2}|1|33|32|
|f995|bunny|tomax|base|completed|420|1.000000|114.27|0|0|1.0085|840|0|0|0|0 |0|0|5|
|f995|bunny|tomax|extend32|completed|420|1.000000|114.27|0|0|1.0085|840|0|0|0|0 |0|0|5|
|f995|bunny|tomax10|base|completed|1560|1.000000|114.27|0|0|1.0005|3120|0|0|0|0 |0|0|3|
|f995|bunny|tomax10|extend32|completed|1560|1.000000|114.27|0|0|1.0005|3120|0|0|0|0 |0|0|3|
|f995|bunny|cycle|base|completed|541|0.999869|112.84|0|0|0.0373|1085|41|0|33|3 {'seedTriangleInfeasible@0': 1, 'seedTriangleInfeasible@1': 1, 'seedTriangleInfeasible@2': 1}|3|4|8|
|f995|bunny|cycle|extend32|completed|541|0.999869|112.84|0|0|0.0350|1095|48|39|0|13 {'budgetExhausted@0': 9, 'budgetExhausted@1': 4}|0|22|32|
|f995|heart|tomax|base|completed|420|1.000000|118.04|0|0|1.0057|840|0|0|0|0 |0|0|4|
|f995|heart|tomax|extend32|completed|420|1.000000|118.04|0|0|1.0057|840|0|0|0|0 |0|0|4|
|f995|heart|tomax10|base|completed|1560|1.000000|118.04|0|0|1.0003|3120|0|0|0|0 |0|0|2|
|f995|heart|tomax10|extend32|completed|1560|1.000000|118.04|0|0|1.0003|3120|0|0|0|0 |0|0|2|
|f995|heart|cycle|base|completed|541|0.999872|116.60|0|0|0.0446|1082|35|0|28|0 |0|0|8|
|f995|heart|cycle|extend32|completed|541|0.999872|116.60|0|0|0.0406|1091|43|33|0|9 {'budgetExhausted@0': 8, 'budgetExhausted@1': 1}|0|17|32|
|f995|treble|tomax|base|completed|420|1.000000|161.08|0|0|1.0097|840|0|0|0|0 |0|0|6|
|f995|treble|tomax|extend32|completed|420|1.000000|161.08|0|0|1.0097|840|0|0|0|0 |0|0|6|
|f995|treble|tomax10|base|completed|1560|1.000000|161.08|0|0|1.0005|3120|0|0|0|0 |0|0|3|
|f995|treble|tomax10|extend32|completed|1560|1.000000|161.08|0|0|1.0005|3120|0|0|0|0 |0|0|3|
|f995|treble|cycle|base|completed|541|0.999883|159.29|0|0|0.0440|1082|34|0|29|0 |0|0|8|
|f995|treble|cycle|extend32|completed|541|0.999883|159.29|0|0|0.0342|1101|44|36|0|19 {'budgetExhausted@0': 10, 'seedTriangleInfeasible@1': 1, 'budgetExhausted@1': 3, 'seedTriangleInfeasible@0': 1, 'budgetExhausted@2': 4}|2|30|32|
|f995|rabbit-cookie|tomax|base|completed|420|1.000000|121.77|0|0|0.9940|840|0|0|0|0 |0|0|5|
|f995|rabbit-cookie|tomax|extend32|completed|420|1.000000|121.77|0|0|0.9940|840|0|0|0|0 |0|0|5|
|f995|rabbit-cookie|tomax10|base|completed|1560|1.000000|121.77|0|0|1.0002|3120|0|0|0|0 |0|0|2|
|f995|rabbit-cookie|tomax10|extend32|completed|1560|1.000000|121.77|0|0|1.0002|3120|0|0|0|0 |0|0|2|
|f995|rabbit-cookie|cycle|base|completed|541|0.999873|120.29|0|0|0.0399|1082|24|0|21|0 |0|0|8|
|f995|rabbit-cookie|cycle|extend32|completed|541|0.999873|120.29|0|0|0.0365|1087|29|26|0|5 {'budgetExhausted@0': 4, 'budgetExhausted@1': 1}|0|9|32|
|legacy|round|cycle|base|completed|541|0.999871|110.35|0|0|0.0302|1083|41|0|30|1 {'seedTriangleInfeasible@0': 1}|1|2|8|
|legacy|round|cycle|extend32|completed|541|0.999871|110.35|0|0|0.0247|1086|44|31|0|4 {'budgetExhausted@0': 2, 'seedTriangleInfeasible@0': 1, 'budgetExhausted@1': 1}|1|7|32|
|legacy|notes|cycle|base|completed|541|0.999527|58.94|0|0|0.0131|1084|28|0|25|2 {'seedTriangleInfeasible@0': 1, 'seedTriangleInfeasible@1': 1}|2|3|8|
|legacy|notes|cycle|extend32|completed|541|0.999527|58.94|0|0|0.0270|1103|42|38|0|21 {'budgetExhausted@0': 8, 'budgetExhausted@1': 10, 'seedTriangleInfeasible@0': 1, 'budgetExhausted@2': 2}|1|30|32|
|legacy|bunny|cycle|base|completed|541|0.999433|39.42|0|0|0.0210|1085|42|0|34|3 {'seedTriangleInfeasible@0': 1, 'seedTriangleInfeasible@1': 1, 'seedTriangleInfeasible@2': 1}|3|4|8|
|legacy|bunny|cycle|extend32|completed|541|0.999433|39.42|0|0|0.0210|1087|43|32|0|5 {'budgetExhausted@0': 5}|0|10|32|
|legacy|heart|cycle|base|completed|541|0.999431|40.16|0|0|0.0467|1082|29|0|22|0 |0|0|8|
|legacy|heart|cycle|extend32|completed|541|0.999431|40.16|0|0|0.0410|1090|36|23|0|8 {'budgetExhausted@0': 6, 'budgetExhausted@1': 2}|0|14|32|
|legacy|treble|cycle|base|completed|541|0.999515|55.43|0|0|0.0189|1084|33|0|26|2 {'seedTriangleInfeasible@0': 1, 'seedTriangleInfeasible@1': 1}|2|3|8|
|legacy|treble|cycle|extend32|completed|541|0.999515|55.43|0|0|0.0379|1092|41|32|0|10 {'budgetExhausted@0': 7, 'seedTriangleInfeasible@1': 1, 'budgetExhausted@1': 1, 'seedTriangleInfeasible@0': 1}|2|18|32|
|legacy|rabbit-cookie|cycle|base|completed|541|0.999436|41.29|0|0|0.0360|1082|29|0|26|0 |0|0|8|
|legacy|rabbit-cookie|cycle|extend32|completed|541|0.999436|41.29|0|0|0.0360|1088|28|22|0|6 {'budgetExhausted@0': 4, 'budgetExhausted@1': 2}|0|10|32|
|f985|round|cycle|base|completed|541|0.999396|37.73|0|0|0.0480|1082|39|0|33|0 |0|0|8|
|f985|round|cycle|extend32|completed|541|0.999396|37.73|0|0|0.0441|1094|45|32|0|12 {'budgetExhausted@0': 11, 'budgetExhausted@1': 1}|0|23|32|
|f985|notes|cycle|base|completed|541|0.999506|58.11|0|0|0.0338|1083|33|0|29|1 {'seedTriangleInfeasible@0': 1}|1|2|8|
|f985|notes|cycle|extend32|completed|541|0.999506|58.11|0|0|0.0306|1099|41|37|0|17 {'budgetExhausted@0': 6, 'budgetExhausted@1': 8, 'seedTriangleInfeasible@0': 1, 'budgetExhausted@2': 2}|1|24|32|
|f985|bunny|cycle|base|completed|541|0.999397|38.57|0|0|0.0372|1085|38|0|31|3 {'seedTriangleInfeasible@0': 1, 'seedTriangleInfeasible@1': 1, 'seedTriangleInfeasible@2': 1}|3|4|8|
|f985|bunny|cycle|extend32|completed|541|0.999397|38.57|0|0|0.0350|1096|47|38|0|14 {'budgetExhausted@0': 9, 'budgetExhausted@1': 5}|0|23|32|
|f985|heart|cycle|base|completed|541|0.999413|39.86|0|0|0.0443|1082|33|0|27|0 |0|0|8|
|f985|heart|cycle|extend32|completed|541|0.999413|39.86|0|0|0.0406|1092|38|28|0|10 {'budgetExhausted@0': 8, 'budgetExhausted@1': 2}|0|18|32|
|f985|treble|cycle|base|completed|541|0.999495|54.52|0|0|0.0437|1082|32|0|28|0 |0|0|8|
|f985|treble|cycle|extend32|completed|541|0.999495|54.52|0|0|0.0342|1098|42|36|0|16 {'budgetExhausted@0': 9, 'seedTriangleInfeasible@1': 1, 'budgetExhausted@1': 3, 'seedTriangleInfeasible@0': 1, 'budgetExhausted@2': 2}|2|26|32|
|f985|rabbit-cookie|cycle|base|completed|541|0.999418|41.13|0|0|0.0396|1082|23|0|21|0 |0|0|8|
|f985|rabbit-cookie|cycle|extend32|completed|541|0.999418|41.13|0|0|0.0396|1085|24|21|0|3 {'budgetExhausted@0': 3}|0|6|32|

## cycle按阶段与fill分段

```
f995-base round {'toEmpty 0.5<=f<0.95 notConverged': 1, 'toEmpty 0.5<=f<0.95 used8': 4, 'toEmpty f<0.5 notConverged': 22, 'toEmpty f<0.5 used8': 29, 'toStandard f<0.5 notConverged': 13, 'toStandard f<0.5 used8': 18}
f995-base notes {'toEmpty f<0.5 notConverged': 27, 'toEmpty f<0.5 used8': 29, 'toStandard f<0.5 fail:seedTriangleInfeasible': 1, 'toStandard f<0.5 notConverged': 5, 'toStandard f<0.5 used8': 7}
f995-base bunny {'toEmpty f<0.5 notConverged': 22, 'toEmpty f<0.5 used8': 25, 'toStandard f<0.5 fail:seedTriangleInfeasible': 3, 'toStandard f<0.5 notConverged': 11, 'toStandard f<0.5 used8': 16}
f995-base heart {'toEmpty f<0.5 notConverged': 20, 'toEmpty f<0.5 used8': 22, 'toStandard f<0.5 notConverged': 8, 'toStandard f<0.5 used8': 13}
f995-base treble {'toEmpty f<0.5 notConverged': 23, 'toEmpty f<0.5 used8': 26, 'toStandard f<0.5 notConverged': 6, 'toStandard f<0.5 used8': 8}
f995-base rabbit-cookie {'toEmpty f<0.5 notConverged': 19, 'toEmpty f<0.5 used8': 21, 'toStandard f<0.5 notConverged': 2, 'toStandard f<0.5 used8': 3}
f995-extend32 round {'toEmpty 0.5<=f<0.95 used8': 4, 'toEmpty f<0.5 fail:budgetExhausted': 11, 'toEmpty f<0.5 used8': 38, 'toStandard f<0.5 used8': 19}
f995-extend32 notes {'toEmpty f<0.5 fail:budgetExhausted': 13, 'toEmpty f<0.5 used8': 28, 'toStandard f<0.5 fail:budgetExhausted': 8, 'toStandard f<0.5 fail:seedTriangleInfeasible': 1, 'toStandard f<0.5 used8': 13}
f995-extend32 bunny {'toEmpty f<0.5 fail:budgetExhausted': 10, 'toEmpty f<0.5 used8': 30, 'toStandard f<0.5 fail:budgetExhausted': 3, 'toStandard f<0.5 used8': 18}
f995-extend32 heart {'toEmpty f<0.5 fail:budgetExhausted': 9, 'toEmpty f<0.5 used8': 30, 'toStandard f<0.5 used8': 13}
f995-extend32 treble {'toEmpty f<0.5 fail:budgetExhausted': 14, 'toEmpty f<0.5 used8': 29, 'toStandard f<0.5 fail:budgetExhausted': 3, 'toStandard f<0.5 fail:seedTriangleInfeasible': 2, 'toStandard f<0.5 used8': 15}
f995-extend32 rabbit-cookie {'toEmpty f<0.5 fail:budgetExhausted': 5, 'toEmpty f<0.5 used8': 26, 'toStandard f<0.5 used8': 3}
f985-base round {'toEmpty f<0.5 notConverged': 20, 'toEmpty f<0.5 used8': 21, 'toStandard f<0.5 notConverged': 13, 'toStandard f<0.5 used8': 18}
f985-base notes {'toEmpty f<0.5 notConverged': 24, 'toEmpty f<0.5 used8': 26, 'toStandard f<0.5 fail:seedTriangleInfeasible': 1, 'toStandard f<0.5 notConverged': 5, 'toStandard f<0.5 used8': 7}
f985-base bunny {'toEmpty f<0.5 notConverged': 20, 'toEmpty f<0.5 used8': 22, 'toStandard f<0.5 fail:seedTriangleInfeasible': 3, 'toStandard f<0.5 notConverged': 11, 'toStandard f<0.5 used8': 16}
f985-base heart {'toEmpty f<0.5 notConverged': 19, 'toEmpty f<0.5 used8': 20, 'toStandard f<0.5 notConverged': 8, 'toStandard f<0.5 used8': 13}
f985-base treble {'toEmpty f<0.5 notConverged': 22, 'toEmpty f<0.5 used8': 24, 'toStandard f<0.5 notConverged': 6, 'toStandard f<0.5 used8': 8}
f985-base rabbit-cookie {'toEmpty f<0.5 notConverged': 19, 'toEmpty f<0.5 used8': 20, 'toStandard f<0.5 notConverged': 2, 'toStandard f<0.5 used8': 3}
f985-extend32 round {'toEmpty f<0.5 fail:budgetExhausted': 12, 'toEmpty f<0.5 used8': 26, 'toStandard f<0.5 used8': 19}
f985-extend32 notes {'toEmpty f<0.5 fail:budgetExhausted': 8, 'toEmpty f<0.5 used8': 28, 'toStandard f<0.5 fail:budgetExhausted': 8, 'toStandard f<0.5 fail:seedTriangleInfeasible': 1, 'toStandard f<0.5 used8': 13}
f985-extend32 bunny {'toEmpty f<0.5 fail:budgetExhausted': 11, 'toEmpty f<0.5 used8': 29, 'toStandard f<0.5 fail:budgetExhausted': 3, 'toStandard f<0.5 used8': 18}
f985-extend32 heart {'toEmpty f<0.5 fail:budgetExhausted': 10, 'toEmpty f<0.5 used8': 25, 'toStandard f<0.5 used8': 13}
f985-extend32 treble {'toEmpty f<0.5 fail:budgetExhausted': 11, 'toEmpty f<0.5 used8': 27, 'toStandard f<0.5 fail:budgetExhausted': 3, 'toStandard f<0.5 fail:seedTriangleInfeasible': 2, 'toStandard f<0.5 used8': 15}
f985-extend32 rabbit-cookie {'toEmpty f<0.5 fail:budgetExhausted': 3, 'toEmpty f<0.5 used8': 21, 'toStandard f<0.5 used8': 3}
legacy-base round {'toEmpty f<0.5 fail:seedTriangleInfeasible': 1, 'toEmpty f<0.5 notConverged': 22, 'toEmpty f<0.5 used8': 26, 'toStandard f<0.5 notConverged': 8, 'toStandard f<0.5 used8': 15}
legacy-base notes {'toEmpty f<0.5 notConverged': 20, 'toEmpty f<0.5 used8': 23, 'toStandard f<0.5 fail:seedTriangleInfeasible': 2, 'toStandard f<0.5 notConverged': 5, 'toStandard f<0.5 used8': 5}
legacy-base bunny {'toEmpty f<0.5 notConverged': 26, 'toEmpty f<0.5 used8': 30, 'toStandard f<0.5 fail:seedTriangleInfeasible': 3, 'toStandard f<0.5 notConverged': 8, 'toStandard f<0.5 used8': 12}
legacy-base heart {'toEmpty f<0.5 notConverged': 19, 'toEmpty f<0.5 used8': 20, 'toStandard f<0.5 notConverged': 3, 'toStandard f<0.5 used8': 9}
legacy-base treble {'toEmpty f<0.5 notConverged': 19, 'toEmpty f<0.5 used8': 23, 'toStandard f<0.5 fail:seedTriangleInfeasible': 2, 'toStandard f<0.5 notConverged': 7, 'toStandard f<0.5 used8': 10}
legacy-base rabbit-cookie {'toEmpty f<0.5 notConverged': 25, 'toEmpty f<0.5 used8': 27, 'toStandard f<0.5 notConverged': 1, 'toStandard f<0.5 used8': 2}
legacy-extend32 round {'toEmpty f<0.5 fail:budgetExhausted': 3, 'toEmpty f<0.5 fail:seedTriangleInfeasible': 1, 'toEmpty f<0.5 used8': 29, 'toStandard f<0.5 used8': 15}
legacy-extend32 notes {'toEmpty f<0.5 fail:budgetExhausted': 12, 'toEmpty f<0.5 used8': 28, 'toStandard f<0.5 fail:budgetExhausted': 8, 'toStandard f<0.5 fail:seedTriangleInfeasible': 1, 'toStandard f<0.5 used8': 14}
legacy-extend32 bunny {'toEmpty f<0.5 fail:budgetExhausted': 5, 'toEmpty f<0.5 used8': 32, 'toStandard f<0.5 used8': 11}
legacy-extend32 heart {'toEmpty f<0.5 fail:budgetExhausted': 8, 'toEmpty f<0.5 used8': 27, 'toStandard f<0.5 used8': 9}
legacy-extend32 treble {'toEmpty f<0.5 fail:budgetExhausted': 5, 'toEmpty f<0.5 used8': 25, 'toStandard f<0.5 fail:budgetExhausted': 3, 'toStandard f<0.5 fail:seedTriangleInfeasible': 2, 'toStandard f<0.5 used8': 16}
legacy-extend32 rabbit-cookie {'toEmpty f<0.5 fail:budgetExhausted': 6, 'toEmpty f<0.5 used8': 26, 'toStandard f<0.5 used8': 2}
```
