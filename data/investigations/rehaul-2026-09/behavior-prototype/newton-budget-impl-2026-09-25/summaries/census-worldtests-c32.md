|场景|基线求解|基线用满8次|基线未收敛提交|其末次q最小/中位/最大|实施求解|超过8次|单岛最多|延长合计|失败段（原因@深度）|每帧最多outer（基线→实施）|outer合计（基线→实施）|
|---|---|---|---|---|---|---|---|---|---|---|---|
|BM18|242|1|1|8.9/8.9/8.9|242|1|12|4|-|26→30|493→498|
|BM19|2702|17|9|1.12/3.64/9.78|2702|9|10|14|-|241→242|5900→5914|
|BM2|132|4|0|-|132|0|8|0|-|86→86|252→252|
|C1|480|1|0|-|480|0|8|0|-|28→28|545→545|
|C10|272|8|4|3.08/5.96/8.84|272|4|10|6|seedInfeasible@0 1, seedInfeasible@1 1, seedInfeasible@2 1, seedInfeasible@3 1（基线：seedInfeasible@0 1, seedInfeasible@1 1, seedInfeasible@2 1, seedInfeasible@3 1）|44→46|752→758|
|C11|433|1|0|-|433|0|8|0|-|16→16|505→505|
|C2|1579|3|3|1.65/1.92/20.8|1579|3|10|4|-|49→52|1883→1886|
|C3|134|2|0|-|134|0|8|0|-|31→31|278→278|
|C8|250|1|1|1.28/1.28/1.28|250|1|9|1|-|26→26|371→372|
|G4|160|3|2|3.95/10/16.1|160|2|13|6|-|26→33|409→417|
|GS11|286|34|23|1.08/3.17/1.19e+05|252|13|32|53|outerBudgetExhausted@0 1|18→51|1222→1101|
|GS12|4|2|0|-|4|0|8|0|-|8→8|23→23|
|GS13|624|2|2|46.3/179/312|626|3|32|52|outerBudgetExhausted@0 1|115→178|1029→1092|
|GS16|2|1|0|-|2|0|8|0|seedTriangleInfeasible@0 2（基线：seedTriangleInfeasible@0 2）|13→13|13→13|
|NB1|168|6|2|66.4/3.16e+07/6.32e+07|181|6|32|41|outerBudgetExhausted@0 1（基线：seedTriangleInfeasible@0 1, seedTriangleInfeasible@1 1, seedTriangleInfeasible@2 1, seedTriangleInfeasible@3 1）|16→59|541→666|
|NB2|240|2|0|-|240|0|8|0|-|24→24|580→580|
|NB3|104|10|2|1.01/3.15/5.29|208|8|11|12|-|35→68|287→576|
|NB4|168|6|2|66.4/3.16e+07/6.32e+07|239|10|32|51|outerBudgetExhausted@0 1（基线：seedTriangleInfeasible@0 1, seedTriangleInfeasible@1 1, seedTriangleInfeasible@2 1, seedTriangleInfeasible@3 1）|16→59|541→838|
|NB5|168|6|2|66.4/3.16e+07/6.32e+07|285|10|32|47|outerBudgetExhausted@0 1（基线：seedTriangleInfeasible@0 1, seedTriangleInfeasible@1 1, seedTriangleInfeasible@2 1, seedTriangleInfeasible@3 1）|16→59|541→954|
|W1|24|5|4|9.3/430/941|1|1|22|14|-|30→22|105→22|
|W12|4|1|0|-|4|0|8|0|-|19→19|19→19|
|W13|1|0|0|-|1|0|4|0|infeasibleStart@0 2, infeasibleStart@1 1, infeasibleStart@2 1, infeasibleStart@3 1（基线：infeasibleStart@0 2, infeasibleStart@1 1, infeasibleStart@2 1, infeasibleStart@3 1）|4→4|4→4|
|W16|0|0|0|-|0|0|0|0|seedInfeasible@0 1, seedInfeasible@1 1, seedInfeasible@2 1, seedInfeasible@3 1（基线：seedInfeasible@0 1, seedInfeasible@1 1, seedInfeasible@2 1, seedInfeasible@3 1）|0→0|0→0|
|W17|1|1|1|1.88/1.88/1.88|1|1|9|1|-|8→9|8→9|
|W18|2|1|1|96.5/96.5/96.5|2|1|13|5|-|12→17|12→17|
|W19|1|1|0|-|1|0|8|0|-|8→8|8→8|
|W22|2|0|0|-|2|0|7|0|seedTriangleInfeasible@0 1（基线：seedTriangleInfeasible@0 1）|12→12|12→12|
|W23|8|7|7|1.44/1.75/126|10|8|32|52|acceptPathContact@0 1, outerBudgetExhausted@2 1, seedTriangleInfeasible@0 1, seedTriangleInfeasible@1 1（基线：acceptPathContact@0 1, seedTriangleInfeasible@0 1, seedTriangleInfeasible@1 1）|58→126|58→126|
|W25|1|1|1|468/468/468|1|1|18|10|-|8→18|8→18|
|W34|1128|2|1|4.06/4.06/4.06|1128|1|9|1|-|55→55|2724→2725|
|W35|166|2|2|6.78/9.63/12.5|166|2|12|6|-|34→34|422→428|
|W36|120|1|1|1.71/1.71/1.71|120|1|11|3|-|12→15|237→243|
|W42|4|2|2|1.72/1.72/1.72|4|2|9|2|seedInfeasible@0 1, seedInfeasible@1 1, seedInfeasible@2 1, seedInfeasible@3 1, seedTriangleInfeasible@0 2（基线：seedInfeasible@0 1, seedInfeasible@1 1, seedInfeasible@2 1, seedInfeasible@3 1, seedTriangleInfeasible@0 2）|26→28|26→28|
|W43|630|2|1|1.63/1.63/1.63|630|1|9|1|-|74→75|778→779|
|W47|100|25|15|2.17/13.5/160|100|15|11|25|-|80→100|570→585|
|W49|120|30|18|2.17/13.5/160|120|18|11|30|-|96→120|684→702|
|W50|20|5|3|2.17/13.5/160|20|3|11|5|-|16→20|114→117|
|W51|408|36|30|1.44/1.58/94.8|420|36|32|240|acceptPathContact@0 6, infeasibleStart@0 6, outerBudgetExhausted@2 6, seedInfeasible@0 6, seedInfeasible@1 6, seedInfeasible@2 6, seedInfeasible@3 6, seedTriangleInfeasible@0 12, seedTriangleInfeasible@1 6（基线：acceptPathContact@0 6, infeasibleStart@0 6, seedInfeasible@0 6, seedInfeasible@1 6, seedInfeasible@2 6, seedInfeasible@3 6, seedTriangleInfeasible@0 12, seedTriangleInfeasible@1 6）|546→882|1152→1488|
|W53|240|2|2|6.69e+04/6.69e+04/6.69e+04|240|2|15|14|-|30→44|538→544|
|W55|516|4|1|3.67/3.67/3.67|516|1|9|1|-|49→49|2084→2085|
|W56|40|10|6|2.17/13.5/160|40|6|11|10|-|32→40|228→234|
|W57|60|16|8|2.17/12.5/1.4e+04|60|8|14|17|-|52→65|327→339|
|W58|156|14|4|1.01/1.19/5.29|156|6|11|10|-|49→53|427→434|
|W59|132|5|2|1.01/3.15/5.29|132|2|11|4|-|34→37|503→508|
|W61|260|8|2|334/2.19e+03/4.06e+03|260|2|23|20|-|16→31|1289→1306|
|W65|72|1|1|120/120/120|72|1|11|3|-|13→16|238→241|
|W66|40|5|5|8.22/7.06e+03/8.3e+03|14|12|32|172|outerBudgetExhausted@0 2, outerBudgetExhausted@1 2, outerBudgetExhausted@2 2|41→282|163→282|
|W67|14173|14|11|2.6/1.47e+03/6.88e+03|14175|22|32|103|outerBudgetExhausted@0 1|1027→1033|38459→38615|
|W68|2280|57|31|1.42/9.17/7.38e+03|2280|32|13|55|-|96→95|7069→7146|
|W71|1344|1|0|-|1344|0|8|0|-|356→356|3501→3501|
|W72|48|31|27|1.4/674/4.01e+07|21|18|32|252|outerBudgetExhausted@0 3, outerBudgetExhausted@1 3, outerBudgetExhausted@2 3|64→417|364→417|
|合计|55616|400|240|-|55829|273|-|1347|107（基线91）|-|123055→125009（1.016倍）|
