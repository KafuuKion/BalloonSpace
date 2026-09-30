FILE = "Kernel.swift"
old = '''        let p = parameters
        forEachFormDragEndPoint(substepStart: substepStart) { vertex, normal, weight in
            if state.inverseMasses[vertex] <= 0.0 { return }
            let term = BoundaryFormDrag.evaluate(
                relative: positions[vertex] - substepStart[vertex] - (localAirDisplacement?[vertex] ?? .zero), normal: normal, weight: weight,
                lambda: p.leewardFraction, kappa: p.tangentialRatio,
                viscousNormal: p.viscousNormalSpeed, viscousTangential: p.viscousTangentialSpeed, h: h
            )
            energy += term.energy
            gradient[vertex] += term.gradient
            windGradient[vertex] += term.gradient
        }
        if let rotation = RigidRotationDrag.evaluate('''
new = '''        let p = parameters
        forEachFormDragEndPoint(substepStart: substepStart) { vertex, normal, weight in
            if state.inverseMasses[vertex] <= 0.0 { return }
            let term = BoundaryFormDrag.evaluate(
                relative: positions[vertex] - substepStart[vertex] - (localAirDisplacement?[vertex] ?? .zero), normal: normal, weight: weight,
                lambda: p.leewardFraction, kappa: p.tangentialRatio,
                viscousNormal: 0.0, viscousTangential: 0.0, h: h
            )
            energy += term.energy
            gradient[vertex] += term.gradient
            windGradient[vertex] += term.gradient
        }
        forEachFormDragEndPoint(substepStart: positions) { vertex, normal, weight in
            if state.inverseMasses[vertex] <= 0.0 { return }
            let relative = positions[vertex] - substepStart[vertex] - (localAirDisplacement?[vertex] ?? .zero)
            let term = BoundaryFormDrag.evaluate(relative: relative, normal: normal, weight: weight,
                                                  lambda: 1.0, kappa: 0.0,
                                                  viscousNormal: p.viscousNormalSpeed, viscousTangential: p.viscousTangentialSpeed, h: h)
            let cubicOnly = BoundaryFormDrag.evaluate(relative: relative, normal: normal, weight: weight,
                                                       lambda: 1.0, kappa: 0.0,
                                                       viscousNormal: 0.0, viscousTangential: 0.0, h: h)
            energy += term.energy - cubicOnly.energy
            gradient[vertex] += term.gradient - cubicOnly.gradient
            windGradient[vertex] += term.gradient - cubicOnly.gradient
        }
        if let rotation = RigidRotationDrag.evaluate('''
REPLACEMENTS = [(old, new)]
