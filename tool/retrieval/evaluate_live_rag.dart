import '../../cli/delivery/worker_runtime.dart' show askOllama;
import 'evaluate_repository.dart' show evaluateRepository;

Future<void> main(List<String> args) =>
    evaluateRepository(args, live: askOllama);
