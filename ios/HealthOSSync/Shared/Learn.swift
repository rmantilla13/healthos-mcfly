import Foundation

// What each measurement on the body means: how it's taken, what's typical for adults, what can move it above or below a
// person's own usual, and when to get help. These are the web's words (shared/learn.ts), sources and all: change them
// there, then here. LearnTests fails when the two differ. No clinician has reviewed them. They explain what's possible,
// never what a person has.
struct Learn {
    struct Side {
        let says: String
        let causes: [String]
    }
    struct Source {
        let label: String
        let href: String
    }

    /// How and where on the body the reading is taken.
    let whereTaken: String
    /// What's typical for adults; empty where only a person's own usual means anything.
    let adults: String
    let above: Side
    let below: Side
    /// When to talk to a doctor.
    let check: String
    /// When not to wait; empty where the sources name no emergency.
    let urgent: String
    let sources: [Source]

    /// The explanation that goes with a metric's readings, if there is one (learnKeyOf).
    static func key(of metric: MetricKey) -> String? {
        switch metric {
        case .weight, .bodyFat, .leanMass: "body_composition"
        default: all[metric.rawValue] == nil ? nil : metric.rawValue
        }
    }

    static let all: [String: Learn] = [
        "sleep_hours": Learn(
            whereTaken: "A watch works this out at your wrist. Once you've been still a while, it uses small moves, like rolling over, and tiny changes in your pulse to guess when you're asleep.",
            adults: "Most adults need 7 to 9 hours a night. Deep sleep and REM (dream) sleep each fill about a fifth to a quarter of it, and deep sleep shrinks with age.",
            above: Side(says: "Can go with your body healing or making up for lost sleep. Deep sleep, mostly early in the night, helps repair the body and supports your defenses against germs.",
                         causes: ["Catching up after short nights", "Being sick", "Healing from an injury", "Recovering from a medical procedure"]),
            below: Side(says: "Can leave you foggy, slower or grumpy the next day. REM (dream) sleep, mostly late in the night, works the brain areas you use to learn and make memories.",
                         causes: ["Bedtimes that keep changing", "Screens or bright light at bedtime", "Alcohol close to bedtime", "A big meal close to bedtime", "Stress"]),
            check: "Talk to a doctor if, three or more nights a week, you take over 30 minutes to fall asleep, wake and can't drift off again, or feel tired after a full night, or if someone hears you gasp for breath.",
            urgent: "",
            sources: [
                Source(label: "Cleveland Clinic · Sleep", href: "https://my.clevelandclinic.org/health/body/12148-sleep-basics"),
                Source(label: "NHLBI · Your Guide to Healthy Sleep", href: "https://www.nhlbi.nih.gov/files/docs/public/sleep/healthy_sleep.pdf"),
                Source(label: "Google · Learn about Google Health sleep stages", href: "https://support.google.com/googlehealth/answer/14236712?hl=en"),
            ]),
        "resting_hr": Learn(
            whereTaken: "A watch or band flashes light into the skin of your wrist. Each heartbeat sends a small wave of blood through, and the device spots those changes to count your beats.",
            adults: "60 to 100 beats a minute for most adults who are awake and still. It can be lower in sleep, and in athletes.",
            above: Side(says: "Your heart is beating more often than it usually does at rest. That can be temporary, so see whether it settles over the next few readings.",
                         causes: ["A poor night's sleep", "Coffee and other caffeine", "Smoking", "Pain"]),
            below: Side(says: "It can be good news: a heart in good shape can do its job with fewer beats. Being calm and well rested can lower it too.",
                         causes: ["Getting fitter over time", "Being well rested", "Feeling calm and relaxed", "Some heart and blood pressure medicines"]),
            check: "Talk to a doctor if your resting rate keeps running faster or slower than your usual, especially if you also feel weak, dizzy or close to fainting.",
            urgent: "Get emergency help if you feel your heart suddenly beating far faster or slower than normal for you, especially with chest pain, trouble breathing, dizziness or fainting.",
            sources: [
                Source(label: "American Heart Association · All About Heart Rate", href: "https://www.heart.org/en/health-topics/high-blood-pressure/the-facts-about-high-blood-pressure/all-about-heart-rate-pulse"),
                Source(label: "Cleveland Clinic · Heart rate", href: "https://my.clevelandclinic.org/health/diagnostics/heart-rate"),
                Source(label: "Google Health Help · Track your heart rate with your Pixel Watch or Fitbit device", href: "https://support.google.com/googlehealth/answer/14237938?hl=en"),
            ]),
        "hrv": Learn(
            whereTaken: "A watch or band senses each pulse through the skin of your wrist and works out the tiny gaps in time between beats. An EKG, a heart test done at a clinic, is more exact. It isn't accurate with atrial fibrillation, an uneven heartbeat.",
            adults: "",
            above: Side(says: "Usually good news: it can go with being well rested and coping easily with change. It moves from day to day, so the trend says more than one night.",
                         causes: ["Steady, good-quality sleep", "Easy days after hard training", "Feeling less stressed", "Getting fitter over time"]),
            below: Side(says: "It can go with stress, tiredness or not being fully recovered. After a hard workout, a dip is usually temporary.",
                         causes: ["Short or broken sleep", "Alcohol or caffeine", "A very hard workout", "Stress", "Being ill or dehydrated"]),
            check: "Talk to a doctor if your pulse skips, pauses or races while you're sitting calmly, whatever this number says. Ask them too if a change in it worries you.",
            urgent: "",
            sources: [
                Source(label: "WHOOP · Heart Rate Variability (HRV) Insights & WHOOP Metrics", href: "https://support.whoop.com/s/article/Heart-Rate-Variability-HRV-Insights-WHOOP-Metrics?language=en_US"),
                Source(label: "Cleveland Clinic · Heart rate variability", href: "https://my.clevelandclinic.org/health/symptoms/21773-heart-rate-variability-hrv"),
                Source(label: "Cleveland Clinic · Pulse", href: "https://my.clevelandclinic.org/health/articles/23918-how-to-take-your-pulse"),
                Source(label: "Journal of the Intensive Care Society (hosted by NIH's PubMed Central) · Heart rate variability: Measurement and emerging use in critical care medicine", href: "https://pmc.ncbi.nlm.nih.gov/articles/PMC7238479/"),
            ]),
        "resp_rate": Learn(
            whereTaken: "Some wearables work it out at the wrist. Light sensors time your heartbeats as you sleep: the gaps shorten as you breathe in and stretch as you breathe out.",
            adults: "",
            above: Side(says: "Breathing can speed up with worry, an allergic reaction or a chest infection, and a fever can change it too.",
                         causes: ["Anxiety or panic", "An allergic reaction", "A chest infection"]),
            below: Side(says: "This number usually changes little from night to night. A lot of alcohol or opioid painkillers can slow it, and some studies suggest long-lasting stress can too.",
                         causes: ["Heavy or regular drinking", "Opioid painkillers", "Long-lasting stress or anxiety"]),
            check: "Talk to a doctor if, as an adult, you count fewer than 12 or more than 25 breaths a minute at rest and awake, or if your breathing feels unusually fast or slow and you don't know why.",
            urgent: "Get emergency help for trouble breathing, chest pain, blue or grey skin, lips or nails, or fast breathing at rest that you have never had before.",
            sources: [
                Source(label: "Google Health Help · How do I track breathing rate in the Google Health app?", href: "https://support.google.com/googlehealth/answer/14237113?hl=en"),
                Source(label: "Cleveland Clinic · Tachypnea (fast breathing)", href: "https://my.clevelandclinic.org/health/symptoms/24124-tachypnea"),
                Source(label: "Cleveland Clinic · Bradypnea (slow breathing)", href: "https://my.clevelandclinic.org/health/symptoms/24832-bradypnea"),
            ]),
        "spo2": Learn(
            whereTaken: "A watch or band shines red and infrared light into the skin of your wrist and reads what bounces back. Blood carrying plenty of oxygen reflects more of the red.",
            adults: "Most healthy people read 95% to 100%. Asleep, or living high up, it can run lower; sleep readings are usually above 90%.",
            above: Side(says: "Higher is usually good news, as healthy readings go right up to 100%. Fingertip readers can sometimes read too high on darker skin, so how you feel counts too.",
                         causes: ["A snug band and a still arm", "Warm skin with good blood flow", "Being back down from high altitude"]),
            below: Side(says: "It can be just the reading: a loose band, cold skin, movement or a tattoo can throw it off. Thin air up high and some lung illnesses can lower the real level.",
                         causes: ["A loose band or a moving arm", "Cold skin or low blood flow to it", "High altitude", "A chest illness such as bronchitis"]),
            check: "Talk to a doctor if a fingertip oximeter (a small clip-on reader) shows 92% or lower, or if low watch readings keep worrying you. With a lung condition, ask what is normal for you.",
            urgent: "Get emergency help for trouble breathing, confusion, or blue-looking skin, lips or nails, or if a fingertip oximeter shows 88% or lower.",
            sources: [
                Source(label: "Google Health Help · Track blood oxygen saturation (SpO2) with your Fitbit device", href: "https://support.google.com/googlehealth/answer/14226120?hl=en"),
                Source(label: "Cleveland Clinic · Blood oxygen level", href: "https://my.clevelandclinic.org/health/diagnostics/22447-blood-oxygen-level"),
                Source(label: "NIH MedlinePlus Magazine · Getting an accurate read on pulse oximeters", href: "https://magazine.medlineplus.gov/article/getting-an-accurate-read-on-pulse-oximeters"),
            ]),
        "temperature": Learn(
            whereTaken: "A watch or band checks the skin of your wrist again and again as you sleep, then compares the night with your own usual. A thermometer reads the warmth inside your body.",
            adults: "Skin: everyone has their own usual. For adults, by thermometer: 98.6°F (37°C) is typical, give or take a degree or more.",
            above: Side(says: "A warmer night can go with a warm room, thick bedding or the start of an illness. A rise after ovulation is a normal part of the menstrual cycle.",
                         causes: ["A warm room or heavy bedding", "The start of an illness", "The two weeks after ovulation", "Exercise, for a thermometer reading"]),
            below: Side(says: "Skin cools and warms to keep your insides steady, so a cooler night can simply reflect the room. It also tends to dip in the two weeks before ovulation.",
                         causes: ["A cool room", "Lighter bedding", "The two weeks before ovulation", "Morning, for a thermometer reading"]),
            check: "Talk to a doctor if a fever (100.4°F or 38°C by mouth) lasts more than three days or goes above 103°F (39.4°C). A baby with a fever needs care sooner.",
            urgent: "Get emergency help for a fever with trouble breathing, confusion, a stiff neck, a very bad headache, a seizure or being hard to wake, or if a thermometer reads below 95°F (35°C).",
            sources: [
                Source(label: "Google Health Help · How can Google Health help me track my temperature?", href: "https://support.google.com/googlehealth/answer/14237207?hl=en"),
                Source(label: "Cleveland Clinic · Fever", href: "https://my.clevelandclinic.org/health/symptoms/10880-fever"),
                Source(label: "Cleveland Clinic · Hypothermia (low body temperature)", href: "https://my.clevelandclinic.org/health/diseases/21164-hypothermia-low-body-temperature"),
            ]),
        "glucose": Learn(
            whereTaken: "A tiny sensor under the skin of your arm or belly estimates your sugar every few minutes. Or a meter reads one drop of blood from a pricked finger.",
            adults: "For adults without diabetes: 70 to 99 mg/dL after 8 hours without food. At other times it's 125 or lower most of the time. healthOS shows each day's average, so the two aren't directly comparable.",
            above: Side(says: "Sugar naturally climbs after food, as your body turns carbohydrates into sugar. Being unwell or stressed can also lift it for a while, with or without diabetes.",
                         causes: ["A recent meal, like bread or rice", "Being unwell or injured", "Stress, including from work", "Some medicines, such as steroids"]),
            below: Side(says: "Can go with eating too little or with hard exercise. Low sugar is much less common in people who don't have diabetes.",
                         causes: ["Too little food", "Hard exercise", "Insulin and some diabetes medicines", "Some other medicines"]),
            check: "Talk to a doctor if you don't have diabetes but often see 100 mg/dL or more after 8 hours without food, or if you're often very thirsty, peeing a lot, shaky or dizzy.",
            urgent: "Get emergency help for confusion, passing out or a seizure, for deep, hard breathing or fruity-smelling breath, or for vomiting along with high readings.",
            sources: [
                Source(label: "MedlinePlus · Blood Glucose Test", href: "https://medlineplus.gov/lab-tests/blood-glucose-test/"),
                Source(label: "MedlinePlus · Blood sugar test", href: "https://medlineplus.gov/ency/article/003482.htm"),
                Source(label: "Cleveland Clinic · Hyperglycemia (High Blood Sugar)", href: "https://my.clevelandclinic.org/health/diseases/9815-hyperglycemia-high-blood-sugar"),
            ]),
        "blood_tests": Learn(
            whereTaken: "A small needle takes blood from a vein in your arm, usually on the inside of the elbow. The blood goes into a tube, and a lab measures what's in it.",
            adults: "Each lab sets its own range from large groups of healthy people, so use the one on your report. Children can have different ones.",
            above: Side(says: "Healthy people sometimes land above the lab's range. Albumin, a protein in blood, for example, can be higher when you're low on fluids or take some medicines.",
                         causes: ["Being low on fluids", "Eating before a blood sugar test", "Some medicines, such as steroids"]),
            below: Side(says: "Healthy people sometimes land below the lab's range too. Albumin, a protein in blood, for example, can be lower in pregnancy or after a day or two without food.",
                         causes: ["Pregnancy", "Not eating for a day or two", "Some medicines, like birth control pills"]),
            check: "Talk to a doctor if a result is outside your lab's range, so they can weigh it with your health history, or if you have symptoms even though your results look normal.",
            urgent: "",
            sources: [
                Source(label: "Cleveland Clinic · Basic Metabolic Panel (BMP)", href: "https://my.clevelandclinic.org/health/diagnostics/22020-basic-metabolic-panel-bmp"),
                Source(label: "MedlinePlus · How to Understand Your Lab Results", href: "https://medlineplus.gov/lab-tests/how-to-understand-your-lab-results/"),
                Source(label: "MedlinePlus · Albumin Blood Test", href: "https://medlineplus.gov/lab-tests/albumin-blood-test/"),
            ]),
        "body_composition": Learn(
            whereTaken: "At your feet. As well as weighing you, some home scales pass a weak electrical current from one foot to the other, through four contacts, to estimate body fat. Don't use a scale like that if you're pregnant or have a pacemaker or another implanted device.",
            adults: "It's common for weight to move 2 to 3 pounds (0.9 to 1.4 kg) up or down in a day, including for people at a healthy weight.",
            above: Side(says: "A quick rise is most often water your body is holding for now. A big meal can add a little while you digest it, and strength training can add muscle, which has weight.",
                         causes: ["A salty or starchy meal", "A large meal still digesting", "Hormone changes, such as a period", "Constipation", "Strength training"]),
            below: Side(says: "Can go with eating less, such as when you're unwell. Stress, travel and changes in sleep or routine can move weight either way.",
                         causes: ["Eating less while unwell", "Eating less when stressed", "Being more active over time", "Travel or a change in routine"]),
            check: "Talk to a doctor if your weight changes a lot suddenly and you can't say why, or if you lose 10 pounds (4.5 kg) or 5% of your weight within a year without knowing the reason. Ask soon if you gain weight quickly and your feet swell or you get short of breath.",
            urgent: "",
            sources: [
                Source(label: "FDA · ARIA WiFi Smart Scale 510(k) summary", href: "https://www.accessdata.fda.gov/cdrh_docs/pdf13/K133872.pdf"),
                Source(label: "Cleveland Clinic · 7 Possible Reasons Why Your Weight Fluctuates", href: "https://health.clevelandclinic.org/weight-fluctuations"),
                Source(label: "MedlinePlus · Weight loss – unintentional", href: "https://medlineplus.gov/ency/article/003107.htm"),
                Source(label: "Google Health Help · How do I use my Fitbit scale?", href: "https://support.google.com/googlehealth/answer/14236805"),
                Source(label: "MedlinePlus · Weight gain – unintentional", href: "https://medlineplus.gov/ency/article/003084.htm"),
            ]),
        "steps": Learn(
            whereTaken: "Your legs take the steps, but a watch counts them from your wrist. It feels your movement and picks out the pattern that walking and running make.",
            adults: "It varies a lot: across studies, healthy adults took about 4,000 to 18,000 a day. U.S. averages were about 5,000 to 7,000.",
            above: Side(says: "Usually good news: you moved more than you normally do. A few extra can also slip in when your arms are busy or the ride is bumpy.",
                         causes: ["A longer walk or run", "Errands or chores on foot", "Summer months", "Cooking or busy hands at a desk", "A bumpy drive or bike ride"]),
            below: Side(says: "Often just a quieter day than you normally have. The count can also run a little low when you walk with your arms still.",
                         causes: ["Winter months", "Pushing a stroller", "Pushing a shopping cart"]),
            check: "Talk to a doctor if your legs ache or tire when you walk and feel better after a few minutes' rest, or if you're too tired to do your normal daily activities.",
            urgent: "Call 911 or your local emergency number if you have chest pain, get extremely short of breath, or think you passed out.",
            sources: [
                Source(label: "Google · How accurate are Fitbit devices?", href: "https://support.google.com/googlehealth/answer/14236920?hl=en"),
                Source(label: "Int J Behav Nutr Phys Act (hosted by NIH's PubMed Central) · How many steps/day are enough? For adults", href: "https://pmc.ncbi.nlm.nih.gov/articles/PMC3197470/"),
                Source(label: "MedlinePlus · Warning signs and symptoms of heart disease", href: "https://medlineplus.gov/ency/patientinstructions/000775.htm"),
            ]),
        "strain": Learn(
            whereTaken: "Not one spot on the body. The band adds up how high your heart rate climbs and how long it stays there, plus an estimate of the work your muscles do in training.",
            adults: "",
            above: Side(says: "A bigger day than usual for your heart and muscles. WHOOP says 14 to 17 can build fitness, while 18 and up, \"all out\", can be hard to bounce back from.",
                         causes: ["A long or hard workout", "Lifting weights", "A busy day of work or errands", "Excitement, like watching a big game"]),
            below: Side(says: "An easier day than usual, which can help you recover. WHOOP calls anything under 10 light. The score builds all day, so mornings start low.",
                         causes: ["A rest day", "A gentle walk instead of a workout", "A shorter or easier workout", "The day isn't over yet"]),
            check: "Talk to a doctor if you train a lot and still feel worn out, sore or unable to do your usual after a week or two of rest.",
            urgent: "Call 911 or your local emergency number if you have chest pain, get extremely short of breath, or think you passed out.",
            sources: [
                Source(label: "WHOOP · WHOOP Strain", href: "https://support.whoop.com/s/article/WHOOP-Strain?language=en_US"),
                Source(label: "WHOOP for Developers · WHOOP 101", href: "https://developer.whoop.com/docs/whoop-101/"),
                Source(label: "MedlinePlus · Are you getting too much exercise?", href: "https://medlineplus.gov/ency/patientinstructions/000807.htm"),
                Source(label: "MedlinePlus · Warning signs and symptoms of heart disease", href: "https://medlineplus.gov/ency/patientinstructions/000775.htm"),
            ]),
        "recovery": Learn(
            whereTaken: "Not one spot. As you sleep, the band reads your heartbeat, breathing, skin temperature and blood oxygen, then adds in how long and how soundly you slept.",
            adults: "",
            above: Side(says: "Usually good news: your body can be ready for a harder day. WHOOP colors 67% and up green.",
                         causes: ["Getting the sleep you need", "Regular bed and wake times", "A day of light, gentle movement", "Feeling less stressed"]),
            below: Side(says: "Your body can be under more stress than usual. The score can dip even after a good sleep, so look at the pattern over days, not one morning.",
                         causes: ["A short or restless night", "Alcohol", "A very hard day of exercise", "Travel or stress", "Being ill or dehydrated"]),
            check: "Talk to a doctor if you see sudden drops you can't explain, especially if you also feel unwell.",
            urgent: "",
            sources: [
                Source(label: "WHOOP · WHOOP Recovery", href: "https://support.whoop.com/s/article/WHOOP-Recovery?language=en_US"),
                Source(label: "WHOOP for Developers · WHOOP 101", href: "https://developer.whoop.com/docs/whoop-101/"),
            ]),
        "vo2max": Learn(
            whereTaken: "Read at your wrist while you move outdoors. A light sensor follows your pulse, and motion sensors and GPS follow your pace, to show how hard your heart is working.",
            adults: "What's typical depends on your age and sex, and it normally drops as you get older.",
            above: Side(says: "Usually good news: your body can be getting better at using oxygen when you exercise. The trend over three months or more tells you more than one reading.",
                         causes: ["Exercising more often", "Harder workouts", "Weeks of steady training"]),
            below: Side(says: "Can follow a few quieter weeks. It can also be the day, not you: things that speed up your heart, like heat, can make the watch guess low.",
                         causes: ["A few weeks of less activity", "Very hot weather", "Caffeine", "Not drinking enough water", "Being newly at high altitude"]),
            check: "Talk to a doctor if you get short of breath while resting or lying flat, or if you feel much more tired than normal, whatever the number says.",
            urgent: "Call 911 or your local emergency number if you have chest pain, become extremely short of breath, or think you passed out.",
            sources: [
                Source(label: "Apple · Using Apple Watch to Estimate Cardio Fitness with VO2 max", href: "https://www.apple.com/healthcare/docs/site/Using_Apple_Watch_to_Estimate_Cardio_Fitness_with_VO2_max.pdf"),
                Source(label: "Google · Learn about your VO2 max", href: "https://support.google.com/googlehealth/answer/14237924?hl=en"),
                Source(label: "MedlinePlus · Warning signs and symptoms of heart disease", href: "https://medlineplus.gov/ency/patientinstructions/000775.htm"),
            ]),
    ]
}
