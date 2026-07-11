import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/learning_dna.dart';
import '../services/api_service.dart';

class DNAState {
  final LearningDNA? dna;
  final bool isLoading;
  final String? error;

  const DNAState({this.dna, this.isLoading = false, this.error});

  DNAState copyWith({LearningDNA? dna, bool? isLoading, String? error}) =>
      DNAState(
        dna: dna ?? this.dna,
        isLoading: isLoading ?? this.isLoading,
        error: error,
      );
}

class DNANotifier extends StateNotifier<DNAState> {
  DNANotifier() : super(const DNAState());

  Future<void> fetchDNA() async {
    state = state.copyWith(isLoading: true, error: null);
    try {
      final dna = await ApiService.getLearningDNA();
      state = state.copyWith(dna: dna, isLoading: false);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }
}

final dnaProvider = StateNotifierProvider<DNANotifier, DNAState>((ref) {
  return DNANotifier();
});