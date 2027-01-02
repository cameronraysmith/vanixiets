# flake.lib.providerTerms: each provider a harness module may route a model
# role to, classed by its data terms, with its sources and their read dates.
# Classes:
#
# - "training": may train on, or let people review, what it is sent;
# - "not-training-unverified": training unless an unread account setting is
#   off;
# - "not-training-zdr-pinned": zero retention only with the routing block;
# - "not-used": disabled; no role may name it;
# - "local": a place on the host itself that omp's live.endpoint may point at,
#   listed in `hosts`; no model selector may name it.
#
# `models` limits a class to those model ids; `acceptedUses` lists the settings
# that may name a training provider, judged by flake.lib.ompModelRouting.
{
  flake.lib.providerTerms = {
    anthropic = {
      class = "not-training-unverified";
      sources = [
        {
          title = "Anthropic Consumer Terms of Service, §4 'Our use of Materials' (effective 2025-10-08)";
          url = "https://www.anthropic.com/legal/consumer-terms";
          read = "2026-12-10";
        }
      ];
      notes = [
        "Claude Max is a consumer subscription, so the Consumer Terms apply, not the Commercial Terms."
        "§4 reads: 'We may use Materials to provide, maintain, and improve the Services and to develop other products and services, including training our models, unless you opt out of training through your account settings. Even if you opt out, we will use Materials for model training when: (1) you provide Feedback to us regarding any Materials, or (2) your Materials are flagged for safety review'."
        "The class rests on the training setting being off on every logged-in account, which has not been verified."
      ];
    };

    google-ai-ultra = {
      class = "training";
      sources = [
        {
          title = "Gemini API Additional Terms of Service, 'Unpaid Services' (effective 2026-03-23)";
          url = "https://ai.google.dev/gemini-api/terms";
          read = "2026-12-10";
        }
      ];
      notes = [
        "'Google uses the content you submit to the Services and any generated responses to provide, improve, and develop Google products and services and machine learning technologies.'"
        "'Human reviewers may read, annotate, and process your API input and output.'"
        "The page counts the Gemini API as paid only through a Cloud Project with an active billing account; the Ultra login does not reach it that way."
      ];
      acceptedUses = [
        "retry.fallbackChains.default[backstop]"
        "retry.fallbackChains.plan[backstop]"
        "retry.fallbackChains.task[backstop]"
        "retry.fallbackChains.vision[backstop]"
        "retry.fallbackChains.scout[backstop]"
        "retry.fallbackChains.slow[backstop]"
        "retry.fallbackChains.advisor[backstop]"
        "retry.fallbackChains.anthropic/claude-fable-5-2[backstop]"
        "retry.fallbackChains.smol[backstop]"
        "retry.fallbackChains.commit[backstop]"
        "retry.fallbackChains.tiny[backstop]"
        "retry.fallbackChains.memory[backstop]"
        "retry.fallbackChains.widget[backstop]"
        "modelRoles.review"
        "task.agentModelOverrides.reviewer"
        "task.perCallModelAllow"
      ];
      revisit = {
        decided = "2027-01-02";
        note = "Accepted in the lists named above after every Anthropic entry and before any on the omp pass, as the review role's model, for the reviewer agent through that role, and as an entry of the per-call model allow list, until the privacy work revisits it. The reviewer agent therefore sends the code it reviews to Google on every run.";
      };
    };

    antigravity-cli = {
      class = "training";
      sources = [
        {
          title = "Google Antigravity Additional Terms, §5";
          url = "https://antigravity.google/terms";
          read = "2026-12-10";
        }
        {
          title = "Antigravity settings, CLI tab (telemetry opt-out)";
          url = "https://antigravity.google/docs/settings/?tab=cli";
          read = "2026-12-10";
        }
      ];
      notes = [
        "'We use Interactions to evaluate, develop, and improve Google and Alphabet research, products, services and machine learning technologies.'"
        "'Google employees and contractors may access, view, review and use Interactions.'"
        "The opt-out is the telemetry setting, saved with the account; omp neither sets nor reads it."
        "Disabled in omp through disabledProviders."
      ];
    };

    loopback = {
      class = "local";
      hosts = [
        "127.0.0.1"
        "[::1]"
      ];
      sources = [ ];
      notes = [
        "Not a provider: the hosts a live.endpoint URL may name, which reach only the machine the call starts on."
        "On a multi-account host the loopback port is shared by every account, so the local class says where the traffic goes, not who answers it."
      ];
    };

    openai-codex = {
      class = "not-used";
      sources = [ ];
      notes = [
        "Disabled in omp through disabledProviders; no declared role, list or advisor names it."
        "Its terms were not read for this table. Other harnesses (atomic, codex, hermes) still name it; this table does not judge them."
      ];
    };

    openrouter = {
      class = "not-training-zdr-pinned";
      models = [ "typesafe/jev-1.14" ];
      # The OpenRouter provider-routing block each pinned model's
      # programs.omp.models entry carries exactly, as
      # providers.openrouter.modelOverrides.<model>.compat.extraBody.provider.
      routing = {
        only = [ "typesafe" ];
        allow_fallbacks = false;
        data_collection = "deny";
        zdr = true;
      };
      sources = [
        {
          title = "TypeSafe privacy policy (last updated 2025-11-19)";
          url = "https://typesafe.ai/legal/privacy-policy";
          read = "2026-12-10";
        }
        {
          title = "OpenRouter zero data retention guide";
          url = "https://openrouter.ai/docs/guides/features/zdr";
          read = "2026-12-10";
        }
      ];
      notes = [
        "The Jev judge only. TypeSafe: 'We will not train or fine tune any artificial intelligence or machine learning models on your prompts or other Input.' Its retention clause is open-ended."
        "Zero retention holds only on the endpoint OpenRouter lists under typesafe/zdr, reached with the routing block above. Without it requests reach the standard endpoint."
        "Any other OpenRouter model is unclassified."
      ];
    };

    stencil = {
      class = "not-training-unverified";
      models = [
        "anthropic/claude-opus-5-6"
        "anthropic/claude-sonnet-5-6"
        "jev-1.16.0"
      ];
      sources = [
        {
          title = "Stencil Privacy Policy, §3 'AI Features and Model Training' (effective 2026-12-24)";
          url = "https://stencil.so/legal/privacy";
          read = "2027-01-02";
        }
        {
          title = "Stencil models, data retention per model";
          url = "https://stencil.so/models";
          read = "2027-01-02";
        }
      ];
      notes = [
        "§3 reads: 'We may use Content to improve the Services and to train or fine-tune models unless you opt out in your account settings.' Whatever the setting, content submitted as feedback or flagged for safety review may be used to improve abuse detection."
        "The class rests on the training setting being off on every logged-in account, which has not been verified."
        "The models page lists Spotlight, Jev and Claude Sonnet 5.6 with zero data retention and Claude Opus 5.6 with 30 days; web search goes to Parallel."
        "Any other Stencil model is unclassified."
      ];
    };
  };
}
