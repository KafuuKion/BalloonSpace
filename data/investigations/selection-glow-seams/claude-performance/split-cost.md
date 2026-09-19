# B17主目标拆pass的附件传输代价

- 与渲染器无关的独立测量。1800×1800、bgra8Unorm、4×MSAA私有多重采样纹理，每pass只画一个1像素三角形。
- 附件一份大小：49.44 MB（1800×1800×4样本×4字节）。
- 父版本结构（单pass，clear进、multisampleResolve出）：中位0.289ms，95分位0.295ms。
- 当前结构（clear→store、load→store、load→store、load→multisampleResolve）：中位0.480ms，95分位0.492ms。
- 差额：0.191ms，折合每次store+load往返0.064ms。
