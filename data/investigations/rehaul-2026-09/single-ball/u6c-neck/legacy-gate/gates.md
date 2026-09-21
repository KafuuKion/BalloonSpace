# 轨U6c的legacy三件门禁原始读数（命令见README）

## 参考试验A到E
compare_reference.py: failures=0
剔除elapsedSeconds后md5：494ba77原样源树 bdcf5a12deee0385682f45ed7305dacd / 本分支 bdcf5a12deee0385682f45ed7305dacd（相同）

## 按压 press --quasi --grab 5
force_N	indent_mm	cm漂移_mm	面积/标准	角速度_rad每s	max_lambda
5.0000	20.09	27.78	0.9962	0.01	5.957

## treble放空静置 deflated_idle --shape treble --case baseline
剔除TIMING行后md5：494ba77原样源树 4fbade58d574baef1ecd2b07f96359ca / 本分支 4fbade58d574baef1ecd2b07f96359ca（diff逐字节相同，1330行）
