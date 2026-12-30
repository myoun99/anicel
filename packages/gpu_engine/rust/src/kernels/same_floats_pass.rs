//! A kernel's floats, each operation of them put through one that answers
//! the same on every device (same_floats_probe.wgsl) — over naga's own IR,
//! as a host that opens a plugin would do it.

use std::collections::HashMap;

use naga::proc::Emitter;
use naga::valid::{Capabilities, FunctionInfo, ModuleInfo, ValidationFlags, Validator};
use naga::{
    Arena, BinaryOperator, Block, Expression, Function, Handle, MathFunction, Module, ScalarKind, Span, Statement,
    SwitchCase, TypeInner, UnaryOperator, VectorSize, front,
};

/// What becomes of a float operation.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Way {
    /// Left as it is written: each device's own.
    Raw,
    /// The device's sum or product, nothing fused over it; the builtins the
    /// host's.
    Light,
    /// That, and what is tiny, past the largest or a signed zero made one
    /// thing.
    Held,
    /// All of it in integers.
    Whole,
}

pub(super) const LIBRARY: &str = include_str!("same_floats_probe.wgsl");

/// `source` and the library, read, each float operation of it the `way`'s.
pub(super) fn turned(source: &str, way: Way) -> String {
    let text = format!("{source}\n{LIBRARY}");
    let module = front::wgsl::parse_str(&text).unwrap_or_else(|why| panic!("{}", why.emit_to_string(&text)));
    let info = checked(&module);
    if way == Way::Raw {
        return text;
    }
    let turned = Turn::new(&module, &info, way).module();
    let info = checked(&turned);
    naga::back::wgsl::write_string(&turned, &info, naga::back::wgsl::WriterFlags::empty()).expect("written")
}

fn checked(module: &Module) -> ModuleInfo {
    Validator::new(ValidationFlags::all(), Capabilities::empty())
        .validate(module)
        .unwrap_or_else(|why| panic!("{:?}", why.into_inner()))
}

struct Turn<'a> {
    old: &'a Module,
    info: &'a ModuleInfo,
    way: Way,
    made: Module,
    moved: HashMap<Handle<Function>, Handle<Function>>,
    named: HashMap<String, Handle<Function>>,
}

impl<'a> Turn<'a> {
    fn new(old: &'a Module, info: &'a ModuleInfo, way: Way) -> Self {
        let mut made = old.clone();
        made.functions = Arena::new();
        Turn { old, info, way, made, moved: HashMap::new(), named: HashMap::new() }
    }

    fn module(mut self) -> Module {
        let place = |name: &str| if name.starts_with("same_raw_") { 0 } else { u8::from(!name.starts_with("same_")) + 1 };
        let mut order: Vec<_> = self.old.functions.iter().collect();
        order.sort_by_key(|(_, function)| place(function.name.as_deref().unwrap_or("")));
        for (handle, function) in order {
            let name = function.name.clone().unwrap_or_default();
            let light = name.starts_with("same_light_");
            let made = self.function(function, &self.info[handle], place(&name) > 0, light);
            let at = self.made.functions.append(made, self.old.functions.get_span(handle));
            self.moved.insert(handle, at);
            self.named.insert(name, at);
        }
        for (index, entry) in self.old.entry_points.iter().enumerate() {
            self.made.entry_points[index].function = self.function(&entry.function, self.info.get_entry_point(index), true, false);
        }
        self.made
    }

    fn function(&mut self, old: &Function, info: &FunctionInfo, turns: bool, light: bool) -> Function {
        let self_way = self.way;
        let mut body = Body {
            turn: self,
            old,
            info,
            turns,
            light: light || self_way == Way::Light,
            made: Arena::new(),
            map: HashMap::new(),
            emitter: Emitter::default(),
        };
        for (handle, expression) in old.expressions.iter() {
            if expression.needs_pre_emit() {
                let at = body.made.append(expression.clone(), Span::default());
                body.map.insert(handle, at);
            }
        }
        let mut variables = old.local_variables.clone();
        for (_, variable) in variables.iter_mut() {
            variable.init = variable.init.map(|init| body.constant(init));
        }
        let made = body.block(&old.body);
        let expressions = body.made;
        Function {
            name: old.name.clone(),
            arguments: old.arguments.clone(),
            result: old.result.clone(),
            local_variables: variables,
            expressions,
            named_expressions: Default::default(),
            body: made,
            diagnostic_filter_leaf: old.diagnostic_filter_leaf,
        }
    }
}

struct Body<'t, 'a> {
    turn: &'t mut Turn<'a>,
    old: &'t Function,
    info: &'t FunctionInfo,
    turns: bool,
    /// Whether the barrier alone is enough.
    light: bool,
    made: Arena<Expression>,
    map: HashMap<Handle<Expression>, Handle<Expression>>,
    emitter: Emitter,
}

/// How a builtin of floats is answered.
enum Answer {
    /// As the device does: exact on every one.
    AsIs,
    /// The device's, whose zero may be signed.
    Exact,
    /// The library's, a component at a time.
    Each(&'static str),
    /// The library's, of a vector whole.
    Of(&'static str),
}

fn answer(fun: MathFunction) -> Answer {
    use MathFunction as F;
    match fun {
        F::Abs | F::Min | F::Max | F::Clamp | F::Saturate | F::Sign | F::Step => Answer::AsIs,
        F::Floor | F::Ceil | F::Trunc | F::Round => Answer::Exact,
        F::Sin => Answer::Each("same_sin"),
        F::Cos => Answer::Each("same_cos"),
        F::Tan => Answer::Each("same_tan"),
        F::Exp => Answer::Each("same_exp"),
        F::Exp2 => Answer::Each("same_exp2"),
        F::Log => Answer::Each("same_log"),
        F::Log2 => Answer::Each("same_log2"),
        F::Pow => Answer::Each("same_pow"),
        F::Sqrt => Answer::Each("same_raw_sqrt"),
        F::InverseSqrt => Answer::Each("same_inverse_sqrt"),
        F::Fract => Answer::Each("same_fract"),
        F::Mix => Answer::Each("same_mix"),
        F::Fma => Answer::Each("same_fma"),
        F::SmoothStep => Answer::Each("same_smoothstep"),
        F::Radians => Answer::Each("same_radians"),
        F::Degrees => Answer::Each("same_degrees"),
        F::Dot => Answer::Of("same_dot"),
        F::Length => Answer::Of("same_length"),
        other => panic!("the probe has no {other:?}"),
    }
}

impl Body<'_, '_> {
    fn inner(&self, handle: Handle<Expression>) -> &TypeInner {
        self.info[handle].ty.inner_with(&self.turn.old.types)
    }

    /// The size of a float vector, `Some(None)` of one float, none of what
    /// is no float.
    fn float(&self, handle: Handle<Expression>) -> Option<Option<VectorSize>> {
        match *self.inner(handle) {
            TypeInner::Scalar(scalar) if scalar.kind == ScalarKind::Float => Some(None),
            TypeInner::Vector { size, scalar } if scalar.kind == ScalarKind::Float => Some(Some(size)),
            TypeInner::Matrix { .. } => panic!("the probe has no matrix"),
            _ => None,
        }
    }

    fn size(&self, handle: Handle<Expression>) -> Option<VectorSize> {
        match *self.inner(handle) {
            TypeInner::Vector { size, .. } => Some(size),
            _ => None,
        }
    }

    /// What is nearest to one over a number written where it stands — none
    /// where that would be no plain float.
    fn one_over(&self, handle: Handle<Expression>) -> Option<f32> {
        match self.old.expressions[handle] {
            Expression::Literal(naga::Literal::F32(by)) => {
                let over = 1.0 / by;
                (by.is_normal() && over.is_normal()).then_some(over)
            }
            Expression::Splat { value, .. } => self.one_over(value),
            _ => None,
        }
    }

    /// A literal, which stands in no range that is emitted.
    fn put_aside(&mut self, out: &mut Block, expression: Expression) -> Handle<Expression> {
        self.flush(out);
        let made = self.put(expression);
        self.emitter.start(&self.made);
        made
    }

    /// Whether a whole number is of 24 bits at the most by how it is
    /// written — a byte masked or shifted out of a word — so a float as it
    /// is.
    fn few(&self, handle: Handle<Expression>) -> bool {
        use naga::Literal;
        let word = |handle: Handle<Expression>| match self.old.expressions[handle] {
            Expression::Literal(Literal::U32(word)) => Some(word),
            _ => None,
        };
        match self.old.expressions[handle] {
            Expression::Literal(Literal::U32(word)) => word <= 1 << 24,
            Expression::Binary { op: BinaryOperator::And, left, right } => {
                [left, right].into_iter().any(|side| word(side).is_some_and(|mask| mask < 1 << 24))
            }
            Expression::Binary { op: BinaryOperator::ShiftRight, right, .. } => word(right).is_some_and(|by| (8..32).contains(&by)),
            Expression::Compose { ref components, .. } => components.iter().all(|&part| self.few(part)),
            Expression::Splat { value, .. } => self.few(value),
            _ => false,
        }
    }

    fn put(&mut self, expression: Expression) -> Handle<Expression> {
        self.made.append(expression, Span::default())
    }

    fn flush(&mut self, out: &mut Block) {
        if let Some((statement, span)) = self.emitter.finish(&self.made) {
            out.push(statement, span);
        }
    }

    fn call(&mut self, out: &mut Block, name: &str, arguments: Vec<Handle<Expression>>) -> Handle<Expression> {
        let function = self.turn.named[name];
        self.flush(out);
        let result = self.put(Expression::CallResult(function));
        out.push(Statement::Call { function, arguments, result: Some(result) }, Span::default());
        self.emitter.start(&self.made);
        result
    }

    /// The `at`th component of what was `old`, and is `made`.
    fn part(&mut self, made: Handle<Expression>, size: Option<VectorSize>, at: u32) -> Handle<Expression> {
        match size {
            None => made,
            Some(_) => self.put(Expression::AccessIndex { base: made, index: at }),
        }
    }

    /// `name` of each component of `arguments`, each what it was; one that is
    /// no vector is every component's.
    fn each(&mut self, out: &mut Block, name: &str, size: Option<VectorSize>, arguments: &[Handle<Expression>]) -> Handle<Expression> {
        let sizes: Vec<_> = arguments.iter().map(|&argument| self.size(argument)).collect();
        let made: Vec<_> = arguments.iter().map(|argument| self.map[argument]).collect();
        let count = size.map_or(1, |size| size as u32);
        let parts: Vec<_> = (0..count)
            .map(|at| {
                let of = made.iter().zip(&sizes).map(|(&made, &size)| self.part(made, size, at)).collect();
                self.call(out, name, of)
            })
            .collect();
        self.together(size, parts)
    }

    fn together(&mut self, size: Option<VectorSize>, parts: Vec<Handle<Expression>>) -> Handle<Expression> {
        let Some(size) = size else { return parts[0] };
        let inner = TypeInner::Vector { size, scalar: naga::Scalar::F32 };
        let ty = self.turn.made.types.insert(naga::Type { name: None, inner }, Span::default());
        self.put(Expression::Compose { ty, components: parts })
    }

    /// What the device made, held.
    fn held(&mut self, out: &mut Block, size: Option<VectorSize>, made: Handle<Expression>) -> Handle<Expression> {
        let name = if self.light { "same_raw_light" } else { "same_raw_hold" };
        self.call(out, &format!("{name}{}", size.map_or(1, |size| size as u32)), vec![made])
    }

    fn expression(&mut self, out: &mut Block, handle: Handle<Expression>) {
        let old = &self.old.expressions[handle];
        let float = self.float(handle);
        let made = match *old {
            Expression::Binary { op, left, right } if self.turns && float.is_some() => {
                let size = float.expect("a float");
                let whole = self.turn.way == Way::Whole;
                let over = self.one_over(right);
                match (op, over) {
                    // By a number written there: times what is nearest to one
                    // over it, within the last place and a half.
                    (BinaryOperator::Divide, Some(over)) => {
                        let by = self.put_aside(out, Expression::Literal(naga::Literal::F32(over)));
                        let left = self.map[&left];
                        if whole {
                            let parts = (0..size.map_or(1, |size| size as u32))
                                .map(|at| {
                                    let part = self.part(left, size, at);
                                    self.call(out, "same_raw_mul", vec![part, by])
                                })
                                .collect();
                            self.together(size, parts)
                        } else {
                            let raw = self.put(Expression::Binary { op: BinaryOperator::Multiply, left, right: by });
                            self.held(out, size, raw)
                        }
                    }
                    (BinaryOperator::Divide, _) => self.each(out, "same_raw_div", size, &[left, right]),
                    (BinaryOperator::Modulo, _) => self.each(out, "same_rem", size, &[left, right]),
                    (BinaryOperator::Add, _) if whole => self.each(out, "same_raw_add", size, &[left, right]),
                    (BinaryOperator::Subtract, _) if whole => self.each(out, "same_raw_sub", size, &[left, right]),
                    (BinaryOperator::Multiply, _) if whole => self.each(out, "same_raw_mul", size, &[left, right]),
                    _ => {
                        let raw = self.remapped(old);
                        let raw = self.put(raw);
                        self.held(out, size, raw)
                    }
                }
            }
            Expression::Unary { op: UnaryOperator::Negate, expr } if self.turns && float.is_some() => {
                self.each(out, "same_raw_neg", float.expect("a float"), &[expr])
            }
            Expression::Math { fun, arg, arg1, arg2, .. } if self.turns && self.float(arg).is_some() => {
                let of: Vec<_> = [Some(arg), arg1, arg2].into_iter().flatten().collect();
                match answer(fun) {
                    Answer::AsIs => {
                        let raw = self.remapped(old);
                        self.put(raw)
                    }
                    Answer::Exact => {
                        let raw = self.remapped(old);
                        let raw = self.put(raw);
                        self.call(out, &format!("same_raw_hold{}", float.expect("a float").map_or(1, |size| size as u32)), vec![raw])
                    }
                    Answer::Each(name) => self.each(out, name, float.expect("a float"), &of),
                    Answer::Of(name) => match self.size(arg) {
                        None => panic!("the probe asks no {fun:?} of one float"),
                        Some(size) => {
                            let made = of.iter().map(|argument| self.map[argument]).collect();
                            self.call(out, &format!("{name}{}", size as u32), made)
                        }
                    },
                }
            }
            Expression::As { expr, convert: Some(4), kind: ScalarKind::Float } if self.turns && self.float(expr).is_none() => {
                let signed = matches!(
                    *self.inner(expr),
                    TypeInner::Scalar(scalar) | TypeInner::Vector { scalar, .. } if scalar.kind == ScalarKind::Sint
                );
                if self.few(expr) {
                    let raw = self.remapped(old);
                    self.put(raw)
                } else {
                    self.each(out, if signed { "same_from_i32" } else { "same_from_u32" }, float.expect("a float"), &[expr])
                }
            }
            Expression::As { convert: None, kind: ScalarKind::Float, .. } if self.turns => {
                let raw = self.remapped(old);
                let raw = self.put(raw);
                self.call(out, &format!("same_raw_hold{}", float.expect("a float").map_or(1, |size| size as u32)), vec![raw])
            }
            _ => {
                let raw = self.remapped(old);
                self.put(raw)
            }
        };
        self.map.insert(handle, made);
    }

    /// What starts a variable: made of constants alone, and emitted nowhere.
    fn constant(&mut self, handle: Handle<Expression>) -> Handle<Expression> {
        if let Some(&made) = self.map.get(&handle) {
            return made;
        }
        let old = &self.old.expressions[handle];
        match old {
            Expression::Compose { components, .. } => components.iter().for_each(|&part| {
                self.constant(part);
            }),
            Expression::Splat { value, .. } => {
                self.constant(*value);
            }
            other => panic!("the probe starts a variable by no {other:?}"),
        }
        let made = self.remapped(old);
        let made = self.put(made);
        self.map.insert(handle, made);
        made
    }

    fn remapped(&self, old: &Expression) -> Expression {
        let at = |handle: Handle<Expression>| self.map[&handle];
        match *old {
            Expression::Compose { ty, ref components } => {
                Expression::Compose { ty, components: components.iter().map(|&part| at(part)).collect() }
            }
            Expression::Access { base, index } => Expression::Access { base: at(base), index: at(index) },
            Expression::AccessIndex { base, index } => Expression::AccessIndex { base: at(base), index },
            Expression::Splat { size, value } => Expression::Splat { size, value: at(value) },
            Expression::Swizzle { size, vector, pattern } => Expression::Swizzle { size, vector: at(vector), pattern },
            Expression::Load { pointer } => Expression::Load { pointer: at(pointer) },
            Expression::Unary { op, expr } => Expression::Unary { op, expr: at(expr) },
            Expression::Binary { op, left, right } => Expression::Binary { op, left: at(left), right: at(right) },
            Expression::Select { condition, accept, reject } => {
                Expression::Select { condition: at(condition), accept: at(accept), reject: at(reject) }
            }
            Expression::Relational { fun, argument } => Expression::Relational { fun, argument: at(argument) },
            Expression::Math { fun, arg, arg1, arg2, arg3 } => {
                Expression::Math { fun, arg: at(arg), arg1: arg1.map(at), arg2: arg2.map(at), arg3: arg3.map(at) }
            }
            Expression::As { expr, kind, convert } => Expression::As { expr: at(expr), kind, convert },
            Expression::ArrayLength(expr) => Expression::ArrayLength(at(expr)),
            ref other => panic!("the probe has no {other:?}"),
        }
    }

    fn block(&mut self, old: &Block) -> Block {
        let mut out = Block::new();
        for (statement, &span) in old.span_iter() {
            let at = |body: &Self, handle: &Handle<Expression>| body.map[handle];
            let made = match statement {
                Statement::Emit(range) => {
                    self.emitter.start(&self.made);
                    for handle in range.clone() {
                        self.expression(&mut out, handle);
                    }
                    self.flush(&mut out);
                    continue;
                }
                Statement::Block(inner) => Statement::Block(self.block(inner)),
                Statement::If { condition, accept, reject } => {
                    Statement::If { condition: at(self, condition), accept: self.block(accept), reject: self.block(reject) }
                }
                Statement::Switch { selector, cases } => Statement::Switch {
                    selector: at(self, selector),
                    cases: cases
                        .iter()
                        .map(|case| SwitchCase { value: case.value, body: self.block(&case.body), fall_through: case.fall_through })
                        .collect(),
                },
                Statement::Loop { body, continuing, break_if } => {
                    let (body, continuing) = (self.block(body), self.block(continuing));
                    Statement::Loop { body, continuing, break_if: break_if.map(|handle| self.map[&handle]) }
                }
                Statement::Return { value } => Statement::Return { value: value.map(|handle| self.map[&handle]) },
                Statement::Store { pointer, value } => Statement::Store { pointer: at(self, pointer), value: at(self, value) },
                Statement::Call { function, arguments, result } => {
                    let function = self.turn.moved[function];
                    let arguments = arguments.iter().map(|argument| self.map[argument]).collect();
                    let result = result.map(|old| {
                        let made = self.made.append(Expression::CallResult(function), Span::default());
                        self.map.insert(old, made);
                        made
                    });
                    Statement::Call { function, arguments, result }
                }
                Statement::Break | Statement::Continue | Statement::ControlBarrier(_) => statement.clone(),
                other => panic!("the probe has no {other:?}"),
            };
            out.push(made, span);
        }
        out
    }
}
