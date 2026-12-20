-- Local, deterministic English topic hints. No article is sent to an AI service.
local Topics = {}
local rules = {
    { "Technology", { "artificial intelligence", "machine learning", "software", "programming", "technology", "ai", "llm", "computer", "startup", "cybersecurity" } },
    { "Business & Finance", { "finance", "investing", "investment", "economy", "business", "market", "inflation", "stocks", "banking", "economic" } },
    { "Politics & Society", { "politics", "election", "democracy", "government", "geopolitics", "policy", "congress", "society", "war", "political" } },
    { "Science", { "science", "physics", "biology", "chemistry", "astronomy", "space", "climate", "scientific", "quantum", "evolution" } },
    { "Health & Wellbeing", { "health", "medicine", "fitness", "nutrition", "mental health", "sleep", "exercise", "therapy", "wellbeing" } },
    { "Arts & Culture", { "art", "culture", "literature", "books", "film", "music", "poetry", "fiction", "painting", "history" } },
    { "Food & Travel", { "recipe", "cooking", "food", "travel", "restaurant", "tourism", "journey", "cuisine" } },
    { "Personal Growth", { "productivity", "habits", "career", "self improvement", "personal growth", "mindfulness", "creativity", "leadership" } },
}
function Topics.list()
    local names = {}
    for _, rule in ipairs(rules) do names[#names + 1] = rule[1] end
    names[#names + 1] = "General"
    return names
end
function Topics.valid(name)
    for _, candidate in ipairs(Topics.list()) do if name == candidate then return true end end
    return false
end
function Topics.infer(record)
    local m = type(record.metadata) == "table" and record.metadata or {}
    local fields = {
        { tostring(record.title or ""), 5 }, { tostring(m.subtitle or ""), 3 },
        { tostring(record.publication or ""), 2 },
        { tostring(record.html_content or ""):gsub("<[^>]*>", " "):sub(1, 16000), 1 },
    }
    local chosen, best = "General", 0
    for _, rule in ipairs(rules) do
        local score = 0
        for _, field in ipairs(fields) do
            local words = field[1]:lower()
            for _, term in ipairs(rule[2]) do
                if words:find("%f[%w]" .. term .. "%f[%W]") then score = score + field[2] end
            end
        end
        if score > best then chosen, best = rule[1], score end
    end
    return chosen
end
return Topics
