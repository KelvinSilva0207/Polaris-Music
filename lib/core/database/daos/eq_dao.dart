part of '../app_database.dart';

@DriftAccessor(tables: [EqPresets])
class EqDao extends DatabaseAccessor<AppDatabase> with _$EqDaoMixin {
  EqDao(super.db);

  Stream<List<EqPresetRow>> watchAll() =>
      (select(eqPresets)..orderBy([
            (p) =>
                OrderingTerm(expression: p.isBuiltIn, mode: OrderingMode.desc),
            (p) => OrderingTerm(expression: p.name),
          ]))
          .watch();

  Future<List<EqPresetRow>> getAll() =>
      (select(eqPresets)..orderBy([
            (p) =>
                OrderingTerm(expression: p.isBuiltIn, mode: OrderingMode.desc),
            (p) => OrderingTerm(expression: p.name),
          ]))
          .get();

  Future<EqPresetRow?> byName(String name) =>
      (select(eqPresets)..where((p) => p.name.equals(name))).getSingleOrNull();

  /// Guarda un perfil personalizado.
  ///
  /// Un preset de fábrica nunca se sobreescribe: si [name] coincide con uno,
  /// devuelve su id sin modificar sus datos. Un perfil propio existente se
  /// actualiza conservando `createdAt` e `isBuiltIn`.
  Future<int> save({
    required String name,
    required List<double> bands,
    double preampDb = 0,
    String? configJson,
  }) async {
    final EqPresetRow? existing = await byName(name);
    if (existing != null) {
      if (existing.isBuiltIn) return existing.id;
      await (update(eqPresets)..where((p) => p.id.equals(existing.id))).write(
        EqPresetsCompanion(
          bandsJson: Value(bands.join(',')),
          preampDb: Value(preampDb),
          configJson: Value(configJson),
        ),
      );
      return existing.id;
    }
    return into(eqPresets).insert(
      EqPresetsCompanion.insert(
        name: name,
        bandsJson: bands.join(','),
        preampDb: Value(preampDb),
        configJson: Value(configJson),
      ),
    );
  }

  /// Renombra solo un perfil propio. Devuelve `false` si no existe o es de
  /// fábrica.
  Future<bool> renamePreset(int id, String name) async {
    final int rows =
        await (update(eqPresets)
              ..where((p) => p.id.equals(id) & p.isBuiltIn.equals(false)))
            .write(EqPresetsCompanion(name: Value(name)));
    return rows > 0;
  }

  Future<void> deletePreset(int id) => (delete(
    eqPresets,
  )..where((p) => p.id.equals(id) & p.isBuiltIn.equals(false))).go();
}
