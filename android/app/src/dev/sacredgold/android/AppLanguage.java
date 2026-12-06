package dev.sacredgold.android;

import android.content.Context;
import android.content.SharedPreferences;
import android.content.res.Configuration;
import android.content.res.Resources;
import android.os.LocaleList;
import java.io.IOException;
import java.util.Locale;

final class AppLanguage {
    static final String SYSTEM = "system";
    static final String EXTRA = "launcher_language";
    static final String[] OPTIONS = {SYSTEM, "en", "fr", "de", "it", "es"};

    private AppLanguage() {}

    private static SharedPreferences preferences(Context context) {
        return context.getSharedPreferences("launcher", Context.MODE_PRIVATE);
    }

    static String selection(Context context) {
        String selection = preferences(context).getString(EXTRA, SYSTEM);
        for (String option : OPTIONS) {
            if (option.equals(selection)) {
                return option;
            }
        }
        return SYSTEM;
    }

    static void setSelection(Context context, String option) {
        preferences(context).edit().putString(EXTRA, option).apply();
    }

    static String resolved(Context context) {
        String selection = selection(context);
        if (!SYSTEM.equals(selection)) {
            return selection;
        }
        LocaleList system = Resources.getSystem().getConfiguration().getLocales();
        return supported(system.isEmpty() ? Locale.ROOT : system.get(0));
    }

    static String supported(Locale locale) {
        String language = locale.getLanguage();
        for (int i = 1; i < OPTIONS.length; i++) {
            if (OPTIONS[i].equals(language)) {
                return language;
            }
        }
        return "en";
    }

    static Context context(Context base) {
        return context(base, resolved(base));
    }

    static Context context(Context base, String languageTag) {
        Locale locale = Locale.forLanguageTag(languageTag);
        Configuration configuration = new Configuration(base.getResources().getConfiguration());
        configuration.setLocales(new LocaleList(locale));
        return base.createConfigurationContext(configuration);
    }

    static String text(Context base, int id, Object... args) {
        Context localized = context(base);
        return args.length == 0 ? localized.getString(id) : localized.getString(id, args);
    }

    static String message(Context localized, Throwable error) {
        if (error instanceof LocalizedError) {
            LocalizedError detail = (LocalizedError) error;
            return " " + (detail.arguments.length == 0 ? localized.getString(detail.resource)
                : localized.getString(detail.resource, detail.arguments));
        }
        String message = error.getLocalizedMessage();
        return message == null || message.isEmpty() ? "" : " " + message;
    }

    static final class LocalizedError extends IOException {
        private final int resource;
        private final Object[] arguments;

        LocalizedError(int resource, Object... arguments) {
            this.resource = resource;
            this.arguments = arguments;
        }
    }
}
